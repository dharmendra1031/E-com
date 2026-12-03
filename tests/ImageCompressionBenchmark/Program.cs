using System.Diagnostics;
using SkiaSharp;

var root = args.Length == 1 ? args[0] : Directory.GetCurrentDirectory();
var paths = new[] {
    "Ecommerce/wwwroot/AdminTheame/assets/images/product-2.jpg",
    "Ecommerce/wwwroot/AdminTheame/assets/images/product.jpg",
    "Ecommerce/wwwroot/assets/img/others/1.jpg",
    "Ecommerce/wwwroot/assets/img/slider/11.jpg",
    "Ecommerce/wwwroot/assets/img/product/1.png",
    "Ecommerce/wwwroot/assets/img/product/5.png",
    "Ecommerce/wwwroot/assets/img/product/10.png",
    "Ecommerce/wwwroot/assets/img/others/2.png"
};
var configs = new[] {
    (Name: "JPEG70-800", Format: SKEncodedImageFormat.Jpeg, Quality: 70, Max: 800),
    ("JPEG80-800", SKEncodedImageFormat.Jpeg, 80, 800),
    ("WebP70-800", SKEncodedImageFormat.Webp, 70, 800),
    ("WebP80-800", SKEncodedImageFormat.Webp, 80, 800),
    ("WebP85-800", SKEncodedImageFormat.Webp, 85, 800),
    ("WebP70-250", SKEncodedImageFormat.Webp, 70, 250),
    ("WebP75-600", SKEncodedImageFormat.Webp, 75, 600),
    ("WebP80-1600", SKEncodedImageFormat.Webp, 80, 1600)
};
var totals = new Dictionary<string, long>();
Console.WriteLine("sample,configuration,width,height,bytes,median_encode_ms,rgb_psnr_db,alpha_max_error");
foreach (var path in paths)
{
    using var source = SKBitmap.Decode(Path.Combine(root, path)) ?? throw new InvalidDataException(path);
    foreach (var config in configs)
    {
        using var input = Resize(source, config.Item4, config.Item2 == SKEncodedImageFormat.Jpeg);
        using (var warmup = Encode(input, config.Item2, config.Item3)) { }
        var times = new double[5];
        byte[] bytes = [];
        for (var i = 0; i < times.Length; i++)
        {
            var timer = Stopwatch.StartNew();
            using var data = Encode(input, config.Item2, config.Item3);
            timer.Stop();
            times[i] = timer.Elapsed.TotalMilliseconds;
            bytes = data.ToArray();
        }
        Array.Sort(times);
        using var decoded = SKBitmap.Decode(bytes) ?? throw new InvalidDataException("Output decode failed");
        var (psnr, alphaError) = Compare(input, decoded);
        if (config.Item2 == SKEncodedImageFormat.Webp && alphaError != 0)
            throw new InvalidDataException("WebP alpha changed");
        totals[config.Item1] = totals.GetValueOrDefault(config.Item1) + bytes.Length;
        Console.WriteLine(FormattableString.Invariant(
            $"{Path.GetFileName(path)},{config.Item1},{input.Width},{input.Height},{bytes.Length},{times[2]:F3},{psnr:F2},{alphaError}"));
    }
}
Console.WriteLine("Totals (bytes; JPEG alpha flattened onto white):");
foreach (var item in totals) Console.WriteLine($"{item.Key}: {item.Value}");
using (var alpha = new SKBitmap(64, 64))
{
    for (var y = 0; y < 64; y++)
        for (var x = 0; x < 64; x++)
            alpha.SetPixel(x, y, new SKColor(120, 180, 220, (byte)(x * 4)));
    using var encoded = Encode(alpha, SKEncodedImageFormat.Webp, 80);
    using var decoded = SKBitmap.Decode(encoded.ToArray()) ?? throw new InvalidDataException();
    if (Compare(alpha, decoded).AlphaError != 0) throw new InvalidDataException("Synthetic alpha test failed");
}
Console.WriteLine("Synthetic alpha check: PASS");
// Stress actual decode/resize/encode with a large synthetic source, independent of small theme assets.
byte[] largeInput;
using (var large = new SKBitmap(4000, 3000))
{
    using var canvas = new SKCanvas(large);
    canvas.Clear(SKColors.White);
    using var paint = new SKPaint { Color = SKColors.SteelBlue, IsAntialias = true };
    for (var i = 0; i < 1000; i++)
        canvas.DrawCircle((i * 173) % 4000, (i * 137) % 3000, 12 + i % 150, paint);
    using var encoded = Encode(large, SKEncodedImageFormat.Jpeg, 90);
    largeInput = encoded.ToArray();
}
var stressTimes = new double[16];
var stressBytes = new long[16];
var wall = Stopwatch.StartNew();
Parallel.For(0, stressTimes.Length, new ParallelOptions { MaxDegreeOfParallelism = 4 }, i =>
{
    var timer = Stopwatch.StartNew();
    using var bitmap = SKBitmap.Decode(largeInput) ?? throw new InvalidDataException();
    long size = 0;
    foreach (var target in new[] { (250, 70), (600, 75), (1600, 80) })
    {
        using var resized = Resize(bitmap, target.Item1, false);
        using var encoded = Encode(resized, SKEncodedImageFormat.Webp, target.Item2);
        size += encoded.Size;
    }
    stressTimes[i] = timer.Elapsed.TotalMilliseconds;
    stressBytes[i] = size;
});
wall.Stop();
Array.Sort(stressTimes);
using var process = Process.GetCurrentProcess();
Console.WriteLine(FormattableString.Invariant(
    $"Stress: 16 images, 4 workers, 12 MP synthetic JPEG; wall_ms={wall.Elapsed.TotalMilliseconds:F1}; p95_ms={stressTimes[14]:F1}; total_variant_bytes={stressBytes.Sum()}; process_peak_working_set_bytes={process.PeakWorkingSet64}"));

static SKBitmap Resize(SKBitmap source, int max, bool flatten)
{
    var ratio = Math.Min(1d, (double)max / Math.Max(source.Width, source.Height));
    var w = Math.Max(1, (int)Math.Round(source.Width * ratio));
    var h = Math.Max(1, (int)Math.Round(source.Height * ratio));
    var output = new SKBitmap(w, h, SKColorType.Rgba8888, flatten ? SKAlphaType.Opaque : SKAlphaType.Premul);
    using var canvas = new SKCanvas(output);
    canvas.Clear(flatten ? SKColors.White : SKColors.Transparent);
    canvas.DrawBitmap(source, new SKRect(0, 0, w, h));
    return output;
}
static SKData Encode(SKBitmap bitmap, SKEncodedImageFormat format, int quality) =>
    bitmap.Encode(format, quality) ?? throw new InvalidDataException("Encoding failed");
static (double Psnr, int AlphaError) Compare(SKBitmap a, SKBitmap b)
{
    if (a.Width != b.Width || a.Height != b.Height) throw new InvalidDataException("Dimensions changed");
    double squared = 0;
    var maxAlpha = 0;
    long channels = 0;
    for (var y = 0; y < a.Height; y++)
        for (var x = 0; x < a.Width; x++)
        {
            var p = a.GetPixel(x, y);
            var q = b.GetPixel(x, y);
            maxAlpha = Math.Max(maxAlpha, Math.Abs(p.Alpha - q.Alpha));
            if (p.Alpha == 0) continue;
            squared += Math.Pow(p.Red - q.Red, 2) + Math.Pow(p.Green - q.Green, 2) + Math.Pow(p.Blue - q.Blue, 2);
            channels += 3;
        }
    return (squared == 0 || channels == 0 ? double.PositiveInfinity : 10 * Math.Log10(255d * 255d / (squared / channels)), maxAlpha);
}
