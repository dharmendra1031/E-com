SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO
IF COL_LENGTH('dbo.VendorProductSubmissions','PublishedBy') IS NULL
BEGIN
    ALTER TABLE dbo.VendorProductSubmissions ADD PublishedBy int NULL REFERENCES dbo.Users(UserId),PublishedAtUtc datetime2 NULL;
END;
GO
IF OBJECT_ID('dbo.CK_VendorProductSubmission_Publication','C') IS NULL
    ALTER TABLE dbo.VendorProductSubmissions WITH CHECK ADD CONSTRAINT CK_VendorProductSubmission_Publication CHECK(
        (PublishedBy IS NULL AND PublishedAtUtc IS NULL) OR
        (PublishedBy IS NOT NULL AND PublishedAtUtc IS NOT NULL AND Status=N'Approved'));
GO
-- Application calls this only in Development with explicit preview and sandbox gates.
-- Do not grant direct execution to untrusted database users. No production release is implied.
CREATE OR ALTER PROCEDURE dbo.PublishVendorSubmissionPreview
    @VendorId int,@SubmissionId bigint,@ActorId int,@ExpectedVersion binary(8)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET ANSI_PADDING ON;
    SET ANSI_WARNINGS ON;
    SET CONCAT_NULL_YIELDS_NULL ON;
    SET ARITHABORT ON;
    SET NUMERIC_ROUNDABORT OFF;
    IF @@TRANCOUNT<>0 OR @ExpectedVersion IS NULL THROW 52952,'Invalid publication request.',1;
    BEGIN TRY
        BEGIN TRAN;
        IF NOT EXISTS(SELECT 1 FROM dbo.Users u WITH(HOLDLOCK) JOIN dbo.[Role] r WITH(HOLDLOCK) ON r.RoleId=u.RoleId
            WHERE u.UserId=@ActorId AND u.IsActive=1 AND r.IsActive=1 AND r.RoleName=N'Admin')
            THROW 52950,'Active admin required.',1;
        IF NOT EXISTS(SELECT 1 FROM dbo.Vendors WITH(HOLDLOCK) WHERE VendorId=@VendorId AND Status='Approved')
            THROW 52951,'Approved vendor required.',1;
        DECLARE @ListingId int,@ProductId int,@Requested int,@Version binary(8),@PublishedAt datetime2;
        SELECT @ListingId=ApprovedListingId,@ProductId=ApprovedProductId,@Requested=OpeningStock,
            @Version=RowVersion,@PublishedAt=PublishedAtUtc
        FROM dbo.VendorProductSubmissions WITH(UPDLOCK,HOLDLOCK)
        WHERE SubmissionId=@SubmissionId AND VendorId=@VendorId AND Status=N'Approved';
        IF @ListingId IS NULL THROW 52951,'Approved submission unavailable.',1;
        IF @Version<>@ExpectedVersion OR @PublishedAt IS NOT NULL OR @Requested<=0
            THROW 52952,'Stale, already published or zero-stock submission.',1;
        IF NOT EXISTS(SELECT 1 FROM dbo.VendorListings WITH(UPDLOCK,HOLDLOCK)
            WHERE VendorListingId=@ListingId AND VendorId=@VendorId AND ProductId=@ProductId AND Status='Pending' AND Price>0)
            THROW 52953,'Positive price pending listing required.',1;
        IF NOT EXISTS(SELECT 1 FROM dbo.Products WITH(UPDLOCK,HOLDLOCK) WHERE ProductId=@ProductId)
            THROW 52953,'Mapped product missing.',1;
        IF NOT EXISTS(SELECT 1 FROM dbo.InventoryBalances WITH(UPDLOCK,HOLDLOCK)
            WHERE VendorListingId=@ListingId AND OnHandQuantity=@Requested AND ReservedQuantity=0)
            OR NOT EXISTS(SELECT 1 FROM dbo.InventoryTransactions WITH(UPDLOCK,HOLDLOCK)
                WHERE VendorListingId=@ListingId AND SourceType='OpeningStock' AND SourceId=@VendorId
                AND SourceLineId=@ListingId AND OnHandDelta=@Requested AND ReservedDelta=0 AND LEN(Reason)>0)
            OR (SELECT COUNT_BIG(*) FROM dbo.InventoryTransactions WITH(UPDLOCK,HOLDLOCK)
                WHERE VendorListingId=@ListingId)<>1
            THROW 52954,'Verified opening ledger and unchanged stock required.',1;
        UPDATE dbo.Products SET IsActive=1 WHERE ProductId=@ProductId AND IsActive=0;
        UPDATE dbo.VendorListings SET Status='Approved' WHERE VendorListingId=@ListingId;
        UPDATE dbo.VendorProductSubmissions SET PublishedBy=@ActorId,PublishedAtUtc=SYSUTCDATETIME()
            WHERE SubmissionId=@SubmissionId;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        THROW;
    END CATCH;
END;
GO
