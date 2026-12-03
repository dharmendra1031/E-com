:ON ERROR EXIT
:r 20-vendor-submission-opening-stock.sql
:r 20-vendor-submission-opening-stock.sql
IF DB_NAME()<>N'MarketplaceMigrationTest' THROW 52930,'Disposable database required.',1;
DECLARE @vendor int=(SELECT VendorId FROM dbo.Vendors WHERE VendorCode=N'B'),
        @other int=(SELECT VendorId FROM dbo.Vendors WHERE VendorCode=N'A'),
        @product int=900001,@listing int,@submission bigint,@version binary(8);
INSERT dbo.Products(ProductId,Name,IsActive) VALUES(@product,N'CI staged product',0);
INSERT dbo.VendorListings(VendorId,ProductId,SellerSku,Price,Status) VALUES(@vendor,@product,N'CI-SUBMISSION-STOCK',1.250,'Pending');
SET @listing=SCOPE_IDENTITY();
INSERT dbo.VendorProductSubmissions(VendorId,CreatedBy,RequestId,Name,NameArb,CategoryId,SubCategoryId,SellerSku,Price,OpeningStock,Status,CreatedAtUtc,ReviewedBy,ReviewedAtUtc,ReviewNote,ApprovedProductId,ApprovedListingId)
VALUES(@vendor,1,NEWID(),N'CI staged product',N'اختبار',1,1,N'CI-SUBMISSION-STOCK',1.250,5,N'Approved',SYSUTCDATETIME(),3,SYSUTCDATETIME(),N'CI approved',@product,@listing);
SET @submission=SCOPE_IDENTITY();
SELECT @version=RowVersion FROM dbo.VendorProductSubmissions WHERE SubmissionId=@submission;
BEGIN TRY
    EXEC dbo.PostVendorSubmissionOpeningStock @other,@submission,3,@version,5,N'CI physical count';
    THROW 52931,'Cross-vendor post accepted.',1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER()<>52921 THROW;
END CATCH;
BEGIN TRY
    EXEC dbo.PostVendorSubmissionOpeningStock @vendor,@submission,2,@version,5,N'CI physical count';
    THROW 52932,'Non-admin post accepted.',1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER()<>52920 THROW;
END CATCH;
BEGIN TRY
    EXEC dbo.PostVendorSubmissionOpeningStock @vendor,@submission,3,@version,6,N'CI physical count';
    THROW 52933,'Count mismatch accepted.',1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER()<>52922 THROW;
END CATCH;
IF EXISTS(SELECT 1 FROM dbo.InventoryBalances WHERE VendorListingId=@listing)
    THROW 52934,'Rejected attempt changed stock.',1;
EXEC dbo.PostVendorSubmissionOpeningStock @vendor,@submission,3,@version,5,N'CI physical count';
EXEC dbo.PostVendorSubmissionOpeningStock @vendor,@submission,3,@version,5,N'CI physical count';
BEGIN TRY
    EXEC dbo.PostVendorSubmissionOpeningStock @vendor,@submission,3,@version,5,N'Changed evidence';
    THROW 52935,'Changed retry accepted.',1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER()<>52923 THROW;
END CATCH;
IF NOT EXISTS(SELECT 1 FROM dbo.InventoryBalances WHERE VendorListingId=@listing AND OnHandQuantity=5 AND ReservedQuantity=0)
    OR (SELECT COUNT(*) FROM dbo.InventoryTransactions WHERE VendorListingId=@listing)<>1
    OR EXISTS(SELECT 1 FROM dbo.MarketplaceAvailableOffers WHERE ListingId=@listing)
    OR EXISTS(SELECT 1 FROM dbo.Products WHERE ProductId=@product AND IsActive=1)
    OR EXISTS(SELECT 1 FROM dbo.VendorListings WHERE VendorListingId=@listing AND Status<>'Pending')
    THROW 52936,'Opening ledger or publication boundary failed.',1;
DELETE dbo.InventoryTransactions WHERE VendorListingId=@listing;
DELETE dbo.InventoryBalances WHERE VendorListingId=@listing;
DELETE dbo.VendorProductSubmissions WHERE SubmissionId=@submission;
DELETE dbo.VendorListings WHERE VendorListingId=@listing;
DELETE dbo.Products WHERE ProductId=@product;
PRINT 'Vendor submission opening stock: authorization, count, exact retry, ledger and unpublished state passed.';
GO
