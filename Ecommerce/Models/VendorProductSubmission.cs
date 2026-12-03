using System.ComponentModel.DataAnnotations;
using System.ComponentModel.DataAnnotations.Schema;

namespace EcommerceWebApplication.Models;

[Table("VendorProductSubmissions")]
public class VendorProductSubmission
{
    [Key] public long SubmissionId { get; set; }
    public int VendorId { get; set; }
    public int CreatedBy { get; set; }
    public Guid RequestId { get; set; }
    [MaxLength(200)] public string Name { get; set; } = "";
    [MaxLength(200)] public string NameArb { get; set; } = "";
    public int CategoryId { get; set; }
    public int SubCategoryId { get; set; }
    public int? BrandId { get; set; }
    [MaxLength(20)] public string? Barcode { get; set; }
    [MaxLength(100)] public string SellerSku { get; set; } = "";
    [MaxLength(100)] public string? Model { get; set; }
    [MaxLength(200)] public string? Warranty { get; set; }
    [MaxLength(4000)] public string? Description { get; set; }
    [MaxLength(4000)] public string? DescriptionArb { get; set; }
    [Column(TypeName = "decimal(18,3)")] public decimal Price { get; set; }
    public int OpeningStock { get; set; }
    [MaxLength(20)] public string Status { get; set; } = "Pending";
    public DateTime CreatedAtUtc { get; set; }
    public int? ReviewedBy { get; set; }
    public DateTime? ReviewedAtUtc { get; set; }
    [MaxLength(500)] public string? ReviewNote { get; set; }
    public int? ApprovedProductId { get; set; }
    public int? ApprovedListingId { get; set; }
    public int? PublishedBy { get; set; }
    public DateTime? PublishedAtUtc { get; set; }
    [Timestamp] public byte[] RowVersion { get; set; } = null!;
    public List<VendorProductSubmissionImage> Images { get; set; } = [];
}

[Table("VendorProductSubmissionImages")]
public class VendorProductSubmissionImage
{
    [Key] public long ImageId { get; set; }
    public long SubmissionId { get; set; }
    public VendorProductSubmission Submission { get; set; } = null!;
    public byte[] ImageData { get; set; } = [];
}
