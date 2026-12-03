:ON ERROR EXIT
:r 20-vendor-submission-opening-stock.sql
:r 20-vendor-submission-opening-stock.sql
:r 21-vendor-submission-publication-preview.sql
:r 21-vendor-submission-publication-preview.sql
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
BEGIN TRY
    EXEC dbo.PublishVendorSubmissionPreview @vendor,@submission,3,@version;
    THROW 52955,'Publication without opening stock accepted.',1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER()<>52954 THROW;
END CATCH;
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
-- Exercise the real checkout attachment against the posted opening balance.
-- Publication here is a synthetic disposable-fixture step, not a production activation path.
DECLARE @secondListing int,@order int=900001,@customer int=1,@quote nvarchar(max),
        @expiry datetime2(3)=DATEADD(minute,15,SYSUTCDATETIME()),@request uniqueidentifier=NEWID();
BEGIN TRAN;
UPDATE dbo.Vendors SET Status='Approved' WHERE VendorId IN (@vendor,@other);
UPDATE dbo.Products SET IsActive=1 WHERE ProductId=@product;
UPDATE dbo.VendorListings SET Status='Approved' WHERE VendorListingId=@listing;
INSERT dbo.VendorListings(VendorId,ProductId,SellerSku,Price,Status)
VALUES(@other,@product,N'CI-SECOND-SELLER',1.500,'Approved');
SET @secondListing=SCOPE_IDENTITY();
-- Second seller uses a synthetic starting balance, isolated by this rollback.
INSERT dbo.InventoryBalances(VendorListingId,OnHandQuantity,ReservedQuantity) VALUES(@secondListing,3,0);
INSERT dbo.InventoryTransactions(VendorListingId,OnHandDelta,ReservedDelta,SourceType,SourceId,SourceLineId,CreatedBy,Reason)
VALUES(@secondListing,3,0,'OpeningStock',@other,@secondListing,3,N'CI second seller');
IF (SELECT COUNT(*) FROM dbo.MarketplaceAvailableOffers WHERE ProductId=@product)<>2
    OR NOT EXISTS(SELECT 1 FROM dbo.MarketplaceAvailableOffers WHERE ListingId=@listing AND Price=1.250 AND AvailableQuantity=5)
    OR NOT EXISTS(SELECT 1 FROM dbo.MarketplaceAvailableOffers WHERE ListingId=@secondListing AND Price=1.500 AND AvailableQuantity=3)
    THROW 52937,'Independent customer offers unavailable.',1;
DECLARE @legacyCartCount int=(SELECT COUNT(*) FROM dbo.CartItems WHERE VendorListingId IS NULL);
DELETE dbo.CartItems WHERE UserId=@customer AND VendorListingId IS NOT NULL;
INSERT dbo.CartItems(UserId,ProductId,Quantity,Price,VendorListingId)
VALUES(@customer,@product,2,1.250,@listing),(@customer,@product,1,1.500,@secondListing);
SET @quote=CONCAT('[{"listingId":',@listing,',"quantity":2,"price":1.250},{"listingId":',@secondListing,',"quantity":1,"price":1.500}]');
INSERT dbo.Orders(OrderId,CustomerId,MarketplaceRequestId,TotalAmount) VALUES(@order,@customer,@request,4.000);
EXEC dbo.AttachMarketplaceOrder @order,@customer,@quote,@expiry;
IF (SELECT COUNT(*) FROM dbo.VendorOrders WHERE OrderId=@order)<>2
    OR (SELECT SUM(MerchandiseSubtotal) FROM dbo.VendorOrders WHERE OrderId=@order)<>4.000
    OR (SELECT COUNT(*) FROM dbo.OrderItems WHERE OrderId=@order AND ProductId=@product AND SellerSkuSnapshot IS NOT NULL)<>2
    OR NOT EXISTS(SELECT 1 FROM dbo.InventoryReservations WHERE OrderId=@order AND VendorListingId=@listing AND Quantity=2 AND Status='Reserved')
    OR NOT EXISTS(SELECT 1 FROM dbo.InventoryReservations WHERE OrderId=@order AND VendorListingId=@secondListing AND Quantity=1 AND Status='Reserved')
    OR NOT EXISTS(SELECT 1 FROM dbo.InventoryBalances WHERE VendorListingId=@listing AND OnHandQuantity=5 AND ReservedQuantity=2)
    OR NOT EXISTS(SELECT 1 FROM dbo.InventoryBalances WHERE VendorListingId=@secondListing AND OnHandQuantity=3 AND ReservedQuantity=1)
    OR NOT EXISTS(SELECT 1 FROM dbo.Orders WHERE OrderId=@order AND Status=1 AND PaymentStatus=2)
    OR EXISTS(SELECT 1 FROM dbo.CartItems WHERE UserId=@customer AND VendorListingId IS NOT NULL)
    OR (SELECT COUNT(*) FROM dbo.CartItems WHERE VendorListingId IS NULL)<>@legacyCartCount
    THROW 52938,'Vendor submission checkout split/reservation failed.',1;

-- Synthetic verified evidence, not a gateway call. Test the real payment ledger on
-- the same two-seller order and original submitted-product opening balance.
DECLARE @invoice bigint=900001;
EXEC dbo.BeginMarketplacePayment @order,@customer;
EXEC dbo.LinkMarketplaceInvoice @order,@invoice,@request;
EXEC dbo.ConfirmMarketplacePayment @order,@invoice,@request,N'CI_SUBMISSION_PAY',4.000,'KWD';
EXEC dbo.ConfirmMarketplacePayment @order,@invoice,@request,N'CI_SUBMISSION_PAY',4.000,'KWD';
IF (SELECT COUNT(*) FROM dbo.Payments WHERE OrderId=@order)<>1
    OR NOT EXISTS(SELECT 1 FROM dbo.Payments WHERE OrderId=@order AND AmountPaid=4.000 AND PaymentStatus=1)
    OR NOT EXISTS(SELECT 1 FROM dbo.Orders WHERE OrderId=@order AND PaymentStatus=1)
    OR NOT EXISTS(SELECT 1 FROM dbo.MarketplacePaymentAttempts WHERE OrderId=@order AND State='Paid' AND InvoiceId=@invoice)
    OR (SELECT COUNT(*) FROM dbo.InventoryReservations WHERE OrderId=@order AND Status='Consumed')<>2
    OR (SELECT COUNT(*) FROM dbo.InventoryTransactions WHERE SourceType='Consume' AND SourceId=@order)<>2
    OR NOT EXISTS(SELECT 1 FROM dbo.InventoryBalances WHERE VendorListingId=@listing AND OnHandQuantity=3 AND ReservedQuantity=0)
    OR NOT EXISTS(SELECT 1 FROM dbo.InventoryBalances WHERE VendorListingId=@secondListing AND OnHandQuantity=2 AND ReservedQuantity=0)
    THROW 52960,'Paid checkout or replay changed inventory or payment incorrectly.',1;
PRINT 'Vendor submission payment: paid order, two consumed reservations, single payment and replay passed.';
ROLLBACK;
IF EXISTS(SELECT 1 FROM dbo.Orders WHERE OrderId=@order)
    OR EXISTS(SELECT 1 FROM dbo.Payments WHERE OrderId=@order)
    OR EXISTS(SELECT 1 FROM dbo.MarketplacePaymentAttempts WHERE OrderId=@order)
    OR EXISTS(SELECT 1 FROM dbo.InventoryTransactions WHERE SourceType='Consume' AND SourceId=@order)
    OR EXISTS(SELECT 1 FROM dbo.VendorOrders WHERE OrderId=@order)
    OR EXISTS(SELECT 1 FROM dbo.InventoryReservations WHERE OrderId=@order)
    OR EXISTS(SELECT 1 FROM dbo.VendorListings WHERE VendorListingId=@secondListing)
    OR NOT EXISTS(SELECT 1 FROM dbo.InventoryBalances WHERE VendorListingId=@listing AND OnHandQuantity=5 AND ReservedQuantity=0)
    OR EXISTS(SELECT 1 FROM dbo.MarketplaceAvailableOffers WHERE ProductId=@product)
    THROW 52939,'Checkout fixture rollback failed.',1;

-- Insufficient quantity must roll back parent, line snapshots, reservation and publication.
BEGIN TRY
    BEGIN TRAN;
    UPDATE dbo.Vendors SET Status='Approved' WHERE VendorId=@vendor;
    UPDATE dbo.Products SET IsActive=1 WHERE ProductId=@product;
    UPDATE dbo.VendorListings SET Status='Approved' WHERE VendorListingId=@listing;
    DELETE dbo.CartItems WHERE UserId=@customer AND VendorListingId IS NOT NULL;
    INSERT dbo.CartItems(UserId,ProductId,Quantity,Price,VendorListingId) VALUES(@customer,@product,6,1.250,@listing);
    SET @quote=CONCAT('[{"listingId":',@listing,',"quantity":6,"price":1.250}]');
    INSERT dbo.Orders(OrderId,CustomerId,MarketplaceRequestId,TotalAmount) VALUES(@order,@customer,@request,7.500);
    EXEC dbo.AttachMarketplaceOrder @order,@customer,@quote,@expiry;
    THROW 52940,'Overselling accepted.',1;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK;
    IF ERROR_NUMBER()<>51404 THROW;
END CATCH;
IF EXISTS(SELECT 1 FROM dbo.Orders WHERE OrderId=@order)
    OR EXISTS(SELECT 1 FROM dbo.OrderItems WHERE OrderId=@order)
    OR EXISTS(SELECT 1 FROM dbo.InventoryReservations WHERE OrderId=@order)
    OR NOT EXISTS(SELECT 1 FROM dbo.InventoryBalances WHERE VendorListingId=@listing AND OnHandQuantity=5 AND ReservedQuantity=0)
    OR EXISTS(SELECT 1 FROM dbo.MarketplaceAvailableOffers WHERE ProductId=@product)
    THROW 52941,'Oversell rollback or visibility failed.',1;
PRINT 'Vendor submission checkout: two sellers, quote, unpaid split order, reservation, oversell rejection and rollback passed.';
-- Exercise the actual gated publication procedure separately from rollback checkout fixtures.
BEGIN TRY
    EXEC dbo.PublishVendorSubmissionPreview @other,@submission,3,@version;
    THROW 52956,'Cross-vendor publication accepted.',1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER()<>52951 THROW;
END CATCH;
BEGIN TRY
    EXEC dbo.PublishVendorSubmissionPreview @vendor,@submission,2,@version;
    THROW 52957,'Non-admin publication accepted.',1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER()<>52950 THROW;
END CATCH;
EXEC dbo.PublishVendorSubmissionPreview @vendor,@submission,3,@version;
BEGIN TRY
    EXEC dbo.PublishVendorSubmissionPreview @vendor,@submission,3,@version;
    THROW 52958,'Duplicate publication accepted.',1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER()<>52952 THROW;
END CATCH;
IF NOT EXISTS(SELECT 1 FROM dbo.MarketplaceAvailableOffers WHERE ListingId=@listing AND AvailableQuantity=5 AND Price=1.250)
    OR NOT EXISTS(SELECT 1 FROM dbo.VendorProductSubmissions WHERE SubmissionId=@submission AND PublishedBy=3 AND PublishedAtUtc IS NOT NULL)
    OR (SELECT COUNT(*) FROM dbo.InventoryTransactions WHERE VendorListingId=@listing)<>1
    THROW 52959,'Publication availability, audit or stock invariant failed.',1;
PRINT 'Vendor submission preview publication: stock prerequisite, authorization, stale retry, offer and audit passed.';
DELETE dbo.InventoryTransactions WHERE VendorListingId=@listing;
DELETE dbo.InventoryBalances WHERE VendorListingId=@listing;
DELETE dbo.VendorProductSubmissions WHERE SubmissionId=@submission;
DELETE dbo.VendorListings WHERE VendorListingId=@listing;
DELETE dbo.Products WHERE ProductId=@product;
PRINT 'Vendor submission opening stock: authorization, count, exact retry, ledger and unpublished state passed.';
GO
