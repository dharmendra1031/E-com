using EcommerceWebApplication.Data;
using Microsoft.EntityFrameworkCore;

namespace EcommerceWebApplication.Helper;

/// <summary>Fail closed for submission-derived activation until the controlled publication path is released.
/// Called inside the existing serializable write transaction. Not conditional on a feature flag:
/// turning intake off must not unlock previously approved submissions. Schema 18 and 19 are required.
/// </summary>
public static class VendorSubmissionPublicationGuard
{
    public static Task<bool> BlockProductActivationAsync(EcommerceDbContext db, int productId, CancellationToken ct) =>
        db.VendorProductSubmissions.AnyAsync(s => s.Status == "Approved" && s.ApprovedProductId == productId, ct);

    public static Task<bool> BlockListingApprovalAsync(EcommerceDbContext db, int listingId, CancellationToken ct) =>
        db.VendorProductSubmissions.AnyAsync(s => s.Status == "Approved" && s.ApprovedListingId == listingId, ct);
}
