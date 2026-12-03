SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
-- Approved submission only. Same opening-stock source identity and ledger as the reviewed import.
-- Inactive catalog products may be prepared, but neither product nor listing is activated.
CREATE OR ALTER PROCEDURE dbo.PostVendorSubmissionOpeningStock
    @VendorId int,
    @SubmissionId bigint,
    @ActorId int,
    @ExpectedVersion binary(8),
    @Quantity bigint,
    @CountReference nvarchar(200)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET ANSI_PADDING ON;
    SET ANSI_WARNINGS ON;
    SET CONCAT_NULL_YIELDS_NULL ON;
    SET ARITHABORT ON;
    SET NUMERIC_ROUNDABORT OFF;
    SET @CountReference=LTRIM(RTRIM(@CountReference));
    IF @@TRANCOUNT<>0 OR @Quantity IS NULL OR @Quantity<1 OR @Quantity>1000000000
        OR @ExpectedVersion IS NULL OR @CountReference IS NULL OR LEN(@CountReference)=0
        THROW 52922,'Invalid opening count or transaction.',1;
    BEGIN TRY
        BEGIN TRAN;
        IF NOT EXISTS(SELECT 1 FROM dbo.Users u WITH(HOLDLOCK) JOIN dbo.[Role] r WITH(HOLDLOCK) ON r.RoleId=u.RoleId
            WHERE u.UserId=@ActorId AND u.IsActive=1 AND r.IsActive=1 AND r.RoleName=N'Admin')
            THROW 52920,'Active admin required.',1;
        IF NOT EXISTS(SELECT 1 FROM dbo.Vendors WITH(HOLDLOCK) WHERE VendorId=@VendorId AND Status='Approved')
            THROW 52921,'Approved vendor required.',1;
        DECLARE @ListingId int,@ProductId int,@Requested int,@Version binary(8);
        SELECT @ListingId=ApprovedListingId,@ProductId=ApprovedProductId,@Requested=OpeningStock,@Version=RowVersion
        FROM dbo.VendorProductSubmissions WITH(UPDLOCK,HOLDLOCK)
        WHERE SubmissionId=@SubmissionId AND VendorId=@VendorId AND Status=N'Approved';
        IF @ListingId IS NULL THROW 52921,'Approved submission unavailable.',1;
        IF @Version<>@ExpectedVersion OR @Requested<>@Quantity
            THROW 52922,'Submission changed or physical count differs from request.',1;
        DECLARE @Status varchar(12);
        SELECT @Status=Status FROM dbo.VendorListings WITH(UPDLOCK,HOLDLOCK)
        WHERE VendorListingId=@ListingId AND VendorId=@VendorId AND ProductId=@ProductId;
        IF @Status IS NULL THROW 52921,'Listing mismatch.',1;
        IF EXISTS(SELECT 1 FROM dbo.InventoryTransactions WITH(UPDLOCK,HOLDLOCK)
            WHERE VendorListingId=@ListingId AND SourceType='OpeningStock')
        BEGIN
            IF NOT EXISTS(SELECT 1 FROM dbo.InventoryTransactions WHERE VendorListingId=@ListingId
                AND SourceType='OpeningStock' AND SourceId=@VendorId AND SourceLineId=@ListingId
                AND OnHandDelta=@Quantity AND ReservedDelta=0 AND CreatedBy=@ActorId
                AND CONVERT(varbinary(400),Reason)=CONVERT(varbinary(400),@CountReference))
                THROW 52923,'Different opening evidence already exists.',1;
            COMMIT;
            RETURN;
        END;
        IF @Status<>'Pending' THROW 52924,'New opening requires a pending listing.',1;
        IF EXISTS(SELECT 1 FROM dbo.InventoryBalances WITH(UPDLOCK,HOLDLOCK) WHERE VendorListingId=@ListingId)
            THROW 52925,'Existing stock requires reconciliation.',1;
        INSERT dbo.InventoryBalances(VendorListingId,OnHandQuantity,ReservedQuantity)
        VALUES(@ListingId,@Quantity,0);
        INSERT dbo.InventoryTransactions(VendorListingId,OnHandDelta,ReservedDelta,SourceType,SourceId,SourceLineId,CreatedBy,Reason)
        VALUES(@ListingId,@Quantity,0,'OpeningStock',@VendorId,@ListingId,@ActorId,@CountReference);
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO
