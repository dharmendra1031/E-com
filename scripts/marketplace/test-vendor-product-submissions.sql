:r 18-vendor-product-submissions.sql
:r 18-vendor-product-submissions.sql
IF DB_NAME()<>N'MarketplaceMigrationTest' THROW 52900,'Disposable database required.',1;
BEGIN TRAN;
DECLARE @vendor int=(SELECT TOP(1) VendorId FROM dbo.Vendors ORDER BY VendorId), @actor int=(SELECT TOP(1) UserId FROM dbo.Users ORDER BY UserId);
DECLARE @productCount int=(SELECT COUNT(*) FROM dbo.Products), @listingCount int=(SELECT COUNT(*) FROM dbo.VendorListings);
INSERT dbo.VendorProductSubmissions(VendorId,CreatedBy,RequestId,Name,NameArb,CategoryId,SubCategoryId,SellerSku,Price,OpeningStock,CreatedAtUtc)
VALUES(@vendor,@actor,NEWID(),N'CI Pending',N'اختبار',1,1,N'CI-PENDING-ONLY',1.250,5,SYSUTCDATETIME());
DECLARE @id bigint=SCOPE_IDENTITY();
-- Synthetic byte payload only verifies isolated storage/FK; codec validation is tested by the .NET image checks.
INSERT dbo.VendorProductSubmissionImages(SubmissionId,ImageData) VALUES(@id,0x524946460000000057454250);
IF NOT EXISTS(SELECT 1 FROM dbo.VendorProductSubmissions s JOIN dbo.VendorProductSubmissionImages i ON i.SubmissionId=s.SubmissionId WHERE s.SubmissionId=@id AND s.Status=N'Pending' AND s.RowVersion IS NOT NULL)
    THROW 52901,'Pending image storage failed.',1;
IF (SELECT COUNT(*) FROM dbo.Products)<>@productCount OR (SELECT COUNT(*) FROM dbo.VendorListings)<>@listingCount
    THROW 52902,'Submission changed active catalog or listings.',1;
ROLLBACK;
PRINT 'Vendor product submission additive schema and isolated storage passed.';
GO
