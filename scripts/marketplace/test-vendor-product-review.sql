:r 19-vendor-product-review.sql
:r 19-vendor-product-review.sql
IF DB_NAME()<>N'MarketplaceMigrationTest' THROW 52911,'Disposable database required.',1;
BEGIN TRAN;
DECLARE @vendor int=(SELECT TOP(1) VendorId FROM dbo.Vendors ORDER BY VendorId), @actor int=(SELECT TOP(1) UserId FROM dbo.Users ORDER BY UserId);
INSERT dbo.VendorProductSubmissions(VendorId,CreatedBy,RequestId,Name,NameArb,CategoryId,SubCategoryId,SellerSku,Price,OpeningStock,CreatedAtUtc)
VALUES(@vendor,@actor,NEWID(),N'CI Review',N'اختبار',1,1,N'CI-REVIEW-ONLY',1.250,5,SYSUTCDATETIME());
DECLARE @id bigint=SCOPE_IDENTITY();
UPDATE dbo.VendorProductSubmissions SET Status=N'Rejected',ReviewedBy=@actor,ReviewedAtUtc=SYSUTCDATETIME(),ReviewNote=N'CI rejected'
WHERE SubmissionId=@id;
IF NOT EXISTS(SELECT 1 FROM dbo.VendorProductSubmissions WHERE SubmissionId=@id AND Status=N'Rejected' AND ApprovedListingId IS NULL)
    THROW 52912,'Review transition failed.',1;
ROLLBACK;
PRINT 'Vendor product review additive schema and rejection transition passed.';
GO
