using EcommerceWebApplication.Helper;
using Microsoft.AspNetCore.Http;
using SkiaSharp;

internal static class ProductImageChecks
{
    public static async Task RunAsync()
    {
        using var large = new SKBitmap(1200, 600);
        using (var canvas = new SKCanvas(large)) canvas.Clear(SKColors.CornflowerBlue);
        using var jpeg = large.Encode(SKEncodedImageFormat.Jpeg, 90);
        var output = await Convert(jpeg.ToArray(), "a.jpg");
        using var decoded = SKBitmap.Decode(output);
        Require(decoded.Width == 800 && decoded.Height == 400, "Resize/aspect ratio");
        Require(output.AsSpan(8, 4).SequenceEqual("WEBP"u8), "Output signature");

        using var tiny = new SKBitmap(40, 20);
        using (var canvas = new SKCanvas(tiny)) canvas.Clear(new SKColor(100, 150, 200, 96));
        using var png = tiny.Encode(SKEncodedImageFormat.Png, 100);
        using var transparent = SKBitmap.Decode(await Convert(png.ToArray(), "a.png"));
        Require(transparent.Width == 40 && transparent.Height == 20, "No upscaling");
        Require(transparent.GetPixel(10, 10).Alpha == 96, "Alpha retained");
        using var webp = SKBitmap.Decode(await Convert(output, "a.webp"));
        Require(webp.Width == 800 && webp.Height == 400, "WebP re-encoded");

        // EXIF APP1 little-endian TIFF with Orientation=6 (90 degrees clockwise).
        byte[] exif = [0xff,0xe1,0x00,0x22,0x45,0x78,0x69,0x66,0,0,
            0x49,0x49,0x2a,0,8,0,0,0,1,0,0x12,1,3,0,1,0,0,0,6,0,0,0,0,0,0,0];
        var jpg = jpeg.ToArray();
        var rotated = jpg.Take(2).Concat(exif).Concat(jpg.Skip(2)).ToArray();
        using var portrait = SKBitmap.Decode(await Convert(rotated, "rotated.jpg"));
        Require(portrait.Width == 400 && portrait.Height == 800, "EXIF orientation");

        await Reject([1,2,3], "fake.webp");
        await Reject(png.ToArray(), "fake.jpg");
        await Reject(new byte[ProductImageProcessor.MaxFileBytes + 1], "large.png");
        await Reject([], "empty.png");
        Require((await ProductImageProcessor.ProcessAsync([], CancellationToken.None)).Count == 0, "Empty batch");
        Console.WriteLine("Product image processing checks passed.");
    }

    private static async Task<byte[]> Convert(byte[] bytes, string name)
    {
        using var stream = new MemoryStream(bytes);
        var file = new FormFile(stream, 0, bytes.Length, "images", name);
        return (await ProductImageProcessor.ProcessAsync([file], CancellationToken.None)).Single();
    }
    private static async Task Reject(byte[] bytes, string name)
    {
        try { await Convert(bytes, name); }
        catch (ProductImageValidationException) { return; }
        throw new InvalidOperationException("Expected rejection: " + name);
    }
    private static void Require(bool condition, string check)
    {
        if (!condition) throw new InvalidOperationException("Image check: " + check);
    }
}
