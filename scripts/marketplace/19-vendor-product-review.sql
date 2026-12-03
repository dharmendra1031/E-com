SET XACT_ABORT ON;
GO
BEGIN TRAN;
IF COL_LENGTH('dbo.VendorProductSubmissions','ReviewedBy') IS NULL
BEGIN
    ALTER TABLE dbo.VendorProductSubmissions ADD ReviewedBy int NULL REFERENCES dbo.Users(UserId),
        ReviewedAtUtc datetime2 NULL, ReviewNote nvarchar(500) NULL,
        ApprovedProductId int NULL REFERENCES dbo.Products(ProductId),
        ApprovedListingId int NULL REFERENCES dbo.VendorListings(VendorListingId);
    DECLARE @old sysname;
    SELECT @old=name FROM sys.check_constraints WHERE parent_object_id=OBJECT_ID('dbo.VendorProductSubmissions')
        AND parent_column_id=COLUMNPROPERTY(OBJECT_ID('dbo.VendorProductSubmissions'),'Status','ColumnId');
    IF @old IS NULL THROW 52910,'Expected pending-only constraint missing.',1;
    DECLARE @dropConstraint nvarchar(max)=N'ALTER TABLE dbo.VendorProductSubmissions DROP CONSTRAINT '+QUOTENAME(@old);
    EXEC sys.sp_executesql @dropConstraint;
END;
IF OBJECT_ID('dbo.CK_VendorProductSubmission_Review','C') IS NULL
    EXEC(N'ALTER TABLE dbo.VendorProductSubmissions WITH CHECK ADD CONSTRAINT CK_VendorProductSubmission_Review CHECK(
        (Status=N''Pending'' AND ReviewedBy IS NULL AND ReviewedAtUtc IS NULL AND ReviewNote IS NULL AND ApprovedProductId IS NULL AND ApprovedListingId IS NULL)
        OR (Status=N''Rejected'' AND ReviewedBy IS NOT NULL AND ReviewedAtUtc IS NOT NULL AND ReviewNote IS NOT NULL AND LEN(ReviewNote)>0 AND ApprovedProductId IS NULL AND ApprovedListingId IS NULL)
        OR (Status=N''Approved'' AND ReviewedBy IS NOT NULL AND ReviewedAtUtc IS NOT NULL AND ReviewNote IS NOT NULL AND LEN(ReviewNote)>0 AND ApprovedProductId IS NOT NULL AND ApprovedListingId IS NOT NULL))');
COMMIT;
GO
