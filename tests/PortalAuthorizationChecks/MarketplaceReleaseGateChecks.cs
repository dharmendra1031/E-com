using EcommerceWebApplication.Controllers;
using EcommerceWebApplication.Helper;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.FileProviders;
using System.Text.Json;

internal static class MarketplaceReleaseGateChecks
{
    private static void Require(bool condition, string message)
    {
        if (!condition) throw new InvalidOperationException(message);
    }

    private static readonly string[] Flags =
    [
        "CustomerOfferPreviewEnabled", "SellerCartEnabled", "SellerCheckoutTestEnabled",
        "SellerSandboxPaymentEnabled", "FinancePreviewEnabled", "SandboxRefundEnabled",
        "VendorMasterEnabled", "VendorInventoryEnabled", "VendorProductSubmissionsEnabled",
        "VendorSubmissionPublicationPreviewEnabled", "SignedWebhookEnabled"
    ];

    public static async Task RunAsync()
    {
        var values = Flags.ToDictionary(f => "Marketplace:" + f, _ => (string?)"true");
        values["ApiUrl"] = "https://apitest.myfatoorah.com";
        var config = new ConfigurationBuilder().AddInMemoryCollection(values).Build();
        var dev = new TestEnvironment { EnvironmentName = "Development" };
        Require(SellerCartAccess.CheckoutEnabled(config, dev) &&
            MarketplacePaymentReconciliation.SandboxEnabled(config, dev) &&
            MarketplaceRefundGateway.Enabled(config, dev), "Valid development gate unexpectedly blocked.");

        // Even accidentally enabling all preview flags must not enable live financial paths.
        using var document = JsonDocument.Parse("{}");
        foreach (var name in new[] { "Production", "Staging" })
        {
            var env = new TestEnvironment { EnvironmentName = name };
            Require(!SellerCartAccess.CheckoutEnabled(config, env) &&
                !MarketplacePaymentReconciliation.SandboxEnabled(config, env) &&
                !MarketplaceRefundGateway.Enabled(config, env), name + " allowed sandbox financial operations.");
            var webhook = new MarketplaceWebhookController(null!, null!, config, env, null!);
            Require(await webhook.Receive(document.RootElement, CancellationToken.None) is NotFoundResult,
                name + " exposed webhook.");
            var vendor = new VendorController(null!, config);
            Require(await vendor.PublishSubmissionPreview(1, 1, "", true, env, CancellationToken.None) is NotFoundResult,
                name + " exposed publication preview.");
        }

        foreach (var flag in new[] { "CustomerOfferPreviewEnabled", "SellerCartEnabled",
            "SellerCheckoutTestEnabled", "SellerSandboxPaymentEnabled" })
        {
            config["Marketplace:" + flag] = "false";
            Require(!MarketplacePaymentReconciliation.SandboxEnabled(config, dev) &&
                !MarketplaceRefundGateway.Enabled(config, dev), "Missing gate accepted: " + flag);
            config["Marketplace:" + flag] = "true";
        }

        foreach (var url in new[] { "http://apitest.myfatoorah.com", "https://api.myfatoorah.com",
            "https://apitest.myfatoorah.com.example.invalid", "https://apitest.myfatoorah.com@evil.invalid",
            "https://apitest.myfatoorah.com:443", "https://apitest.myfatoorah.com?test=1", "" })
        {
            config["ApiUrl"] = url;
            Require(!MarketplacePaymentReconciliation.SandboxEnabled(config, dev), "Unexpected API URL accepted.");
        }
        Console.WriteLine("Marketplace release gates: production/staging denial, flag dependencies, API host and preview endpoint checks passed.");
    }

    private sealed class TestEnvironment : IWebHostEnvironment
    {
        public string EnvironmentName { get; set; } = "Development";
        public string ApplicationName { get; set; } = "MarketplaceReleaseGateChecks";
        public string ContentRootPath { get; set; } = "";
        public IFileProvider ContentRootFileProvider { get; set; } = new NullFileProvider();
        public string WebRootPath { get; set; } = "";
        public IFileProvider WebRootFileProvider { get; set; } = new NullFileProvider();
    }
}
