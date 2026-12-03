using Microsoft.AspNetCore.Http;
using SkiaSharp;

namespace EcommerceWebApplication.Helper;

public sealed class ProductImageValidationException(string message) : Exception(message);

// Shared upload-time processor. No database access, no image processing on storefront reads.
public static class ProductImageProcessor
{
    public const string ContentType = "image/webp";
    public const int MaxDimension = 800;
    public const int Quality = 70;
    public const int MaxFileBytes = 10 * 1024 * 1024;
    public const int MaxBatchBytes = 25 * 1024 * 1024;
    public const int MaxFiles = 10;
    public const long MaxPixels = 25_000_000;
    private static readonly SemaphoreSlim Slots = new(2, 2);

    public static async Task<List<byte[]>> ProcessAsync(IReadOnlyList<IFormFile>? files, CancellationToken ct)
    {
        if (files is null || files.Count == 0) return [];
        if (files.Count > MaxFiles || files.Any(f => f.Length <= 0 || f.Length > MaxFileBytes) ||
            files.Sum(f => f.Length) > MaxBatchBytes)
            throw new ProductImageValidationException("Image limits exceeded: 10 MB per file, 10 files, 25 MB total.");
        if (!await Slots.WaitAsync(0, ct))
            throw new ProductImageValidationException("Image processing is busy. Please retry.");
        try
        {
            var result = new List<byte[]>(files.Count);
            foreach (var file in files)
            {
                ct.ThrowIfCancellationRequested();
                using var stream = file.OpenReadStream();
                // Form files supplied by ASP.NET have a bounded stream. Read only the validated length.
                var bytes = new byte[checked((int)file.Length)];
                try { await stream.ReadExactlyAsync(bytes.AsMemory(), ct); }
                catch (EndOfStreamException) { throw InvalidImage(); }
                result.Add(Encode(bytes, Path.GetExtension(file.FileName)));
            }
            return result;
        }
        finally { Slots.Release(); }
    }

    private static byte[] Encode(byte[] bytes, string extension)
    {
        using var data = SKData.CreateCopy(bytes);
        using var codec = SKCodec.Create(data);
        if (codec == null) throw InvalidImage();
        var format = codec.EncodedFormat;
        var expected = extension.ToLowerInvariant() switch
        {
            ".jpg" or ".jpeg" => SKEncodedImageFormat.Jpeg,
            ".png" => SKEncodedImageFormat.Png,
            ".webp" => SKEncodedImageFormat.Webp,
            ".bmp" => SKEncodedImageFormat.Bmp,
            _ => (SKEncodedImageFormat?)null
        };
        if (expected != format) throw InvalidImage();
        var width = codec.Info.Width;
        var height = codec.Info.Height;
        if (width <= 0 || height <= 0 || (long)width * height > MaxPixels || width > 25000 || height > 25000)
            throw new ProductImageValidationException("Image exceeds the supported dimensions (25 megapixels).");
        if (codec.FrameCount > 1)
            throw new ProductImageValidationException("Animated images are not supported.");
        using var source = new SKBitmap(width, height, SKColorType.Rgba8888, SKAlphaType.Premul);
        if (source.GetPixels() == IntPtr.Zero ||
            codec.GetPixels(source.Info, source.GetPixels()) != SKCodecResult.Success)
            throw InvalidImage();

        var orientation = codec.EncodedOrigin;
        var swapped = orientation is SKEncodedOrigin.LeftTop or SKEncodedOrigin.RightTop or
            SKEncodedOrigin.RightBottom or SKEncodedOrigin.LeftBottom;
        var orientedWidth = swapped ? height : width;
        var orientedHeight = swapped ? width : height;
        var ratio = Math.Min(1d, (double)MaxDimension / Math.Max(orientedWidth, orientedHeight));
        var w = Math.Max(1, (int)Math.Round(orientedWidth * ratio));
        var h = Math.Max(1, (int)Math.Round(orientedHeight * ratio));

        // Map all eight EXIF origins directly into the final resized bitmap.
        var (a,b,c,d,e,f) = orientation switch
        {
            SKEncodedOrigin.TopRight => (-1f,0f,(float)width,0f,1f,0f),
            SKEncodedOrigin.BottomRight => (-1f,0f,(float)width,0f,-1f,(float)height),
            SKEncodedOrigin.BottomLeft => (1f,0f,0f,0f,-1f,(float)height),
            SKEncodedOrigin.LeftTop => (0f,1f,0f,1f,0f,0f),
            SKEncodedOrigin.RightTop => (0f,-1f,(float)height,1f,0f,0f),
            SKEncodedOrigin.RightBottom => (0f,-1f,(float)height,-1f,0f,(float)width),
            SKEncodedOrigin.LeftBottom => (0f,1f,0f,-1f,0f,(float)width),
            _ => (1f,0f,0f,0f,1f,0f)
        };
        var sx = (float)w / orientedWidth;
        var sy = (float)h / orientedHeight;
        using var target = new SKBitmap(w, h, SKColorType.Rgba8888, SKAlphaType.Premul);
        using (var canvas = new SKCanvas(target))
        {
            canvas.Clear(SKColors.Transparent);
            canvas.SetMatrix(new SKMatrix { ScaleX = a*sx, SkewX = b*sx, TransX = c*sx,
                SkewY = d*sy, ScaleY = e*sy, TransY = f*sy, Persp2 = 1 });
            using var paint = new SKPaint { IsAntialias = true, FilterQuality = SKFilterQuality.Medium };
            canvas.DrawBitmap(source, 0, 0, paint);
            canvas.Flush();
        }
        // Re-encoding pixel data drops the original EXIF/XMP payload and never trusts upload MIME.
        using var encoded = target.Encode(SKEncodedImageFormat.Webp, Quality);
        return encoded?.ToArray() ?? throw InvalidImage();
    }

    private static ProductImageValidationException InvalidImage() =>
        new("Invalid image. Upload a valid JPG, PNG, WebP or BMP file.");
}
