SET XACT_ABORT ON;
GO
IF OBJECT_ID(N'dbo.VendorProductSubmissions',N'U') IS NULL
BEGIN
    CREATE TABLE dbo.VendorProductSubmissions(
        SubmissionId bigint IDENTITY PRIMARY KEY,
        VendorId int NOT NULL REFERENCES dbo.Vendors(VendorId),
        CreatedBy int NOT NULL REFERENCES dbo.Users(UserId),
        RequestId uniqueidentifier NOT NULL,
        Name nvarchar(200) NOT NULL,
        NameArb nvarchar(200) NOT NULL,
        CategoryId int NOT NULL CHECK(CategoryId>0),
        SubCategoryId int NOT NULL CHECK(SubCategoryId>0),
        BrandId int NULL CHECK(BrandId>0),
        Barcode nvarchar(20) NULL,
        SellerSku nvarchar(100) NOT NULL,
        Model nvarchar(100) NULL,
        Warranty nvarchar(200) NULL,
        Description nvarchar(4000) NULL,
        DescriptionArb nvarchar(4000) NULL,
        Price decimal(18,3) NOT NULL CHECK(Price>=0),
        OpeningStock int NOT NULL CHECK(OpeningStock>=0),
        Status nvarchar(20) NOT NULL DEFAULT N'Pending' CHECK(Status=N'Pending'),
        CreatedAtUtc datetime2 NOT NULL,
        RowVersion rowversion NOT NULL,
        CONSTRAINT UQ_VendorProductSubmission_Request UNIQUE(VendorId,RequestId)
    );
    CREATE UNIQUE INDEX UX_VendorProductSubmission_Sku ON dbo.VendorProductSubmissions(VendorId,SellerSku);
    CREATE UNIQUE INDEX UX_VendorProductSubmission_Barcode ON dbo.VendorProductSubmissions(VendorId,Barcode) WHERE Barcode IS NOT NULL;
END;
GO
IF OBJECT_ID(N'dbo.VendorProductSubmissionImages',N'U') IS NULL
    CREATE TABLE dbo.VendorProductSubmissionImages(
        ImageId bigint IDENTITY PRIMARY KEY,
        SubmissionId bigint NOT NULL REFERENCES dbo.VendorProductSubmissions(SubmissionId),
        ImageData varbinary(max) NOT NULL CHECK(DATALENGTH(ImageData)>=12 AND DATALENGTH(ImageData)<=10485760)
    );
GO
