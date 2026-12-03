# Isolated SkiaSharp image benchmark

Run from repository root: `dotnet run --project tests/ImageCompressionBenchmark -c Release -- .`.

Uses eight existing theme assets, not production images. Compares JPEG and WebP at the same 800 px bound, then measures proposed 250/600/1600 px variants. No upscaling. JPEG is flattened onto white; WebP preserves alpha. Five timed encode-only repetitions after warmup; RGB PSNR against resized input, not SSIM. Synthetic transparency assertion and 16 synthetic 12 MP decode/resize/encode operations at four workers. Peak working set is process-wide, not per request; runner timing is not a production SLA. Results are printed and retained as CI artifacts. Production web project, DB, configuration and feature flags are unchanged. This benchmark does not validate EXIF rotation, hostile uploads, native dependency deployment, or production concurrency limits.
