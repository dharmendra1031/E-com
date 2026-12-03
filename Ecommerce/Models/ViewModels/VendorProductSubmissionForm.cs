using System.ComponentModel.DataAnnotations;

namespace EcommerceWebApplication.Models.ViewModels;

public class VendorProductSubmissionForm
{
    public int VendorId { get; set; }
    public Guid RequestId { get; set; }
    [Required, StringLength(200)] public string Name { get; set; } = "";
    [Required, StringLength(200)] public string NameArb { get; set; } = "";
    [Range(1,int.MaxValue)] public int CategoryId { get; set; }
    [Range(1,int.MaxValue)] public int SubCategoryId { get; set; }
    public int? BrandId { get; set; }
    [StringLength(20)] public string? Barcode { get; set; }
    [Required,StringLength(100)] public string SellerSku { get; set; } = "";
    [StringLength(100)] public string? Model { get; set; }
    [StringLength(200)] public string? Warranty { get; set; }
    [StringLength(4000)] public string? Description { get; set; }
    [StringLength(4000)] public string? DescriptionArb { get; set; }
    [Range(typeof(decimal),"0","999999999999999.999")] public decimal Price { get; set; }
    [Range(0,int.MaxValue)] public int OpeningStock { get; set; }
    public List<IFormFile> Images { get; set; } = [];
}
public record VendorProductSubmissionRow(long SubmissionId,string Name,string NameArb,string SellerSku,decimal Price,string Status,DateTime CreatedAtUtc,string? ReviewNote);
public record VendorProductSubmissionsPage(int VendorId,int Page,bool HasNext,List<VendorProductSubmissionRow> Rows);

public record VendorProductCandidate(int ProductId,string Name,string? Barcode,string? Model,bool IsActive);

public class VendorSubmissionOpeningStockInfo
{
    public string ListingStatus { get; set; } = "";
    public long? OnHandQuantity { get; set; }
    public long? ReservedQuantity { get; set; }
    public long? PostedQuantity { get; set; }
    public string? CountReference { get; set; }
}
