using System.ComponentModel.DataAnnotations;

namespace Quarry.Depot.Web.Models;

/// <summary>Bound from the request body; model binding runs the attributes, then Validate.</summary>
public class OpenWorkOrderForm : IValidatableObject
{
    [Range(1, int.MaxValue)]
    public int AssetId { get; set; }

    [Required]
    [StringLength(400, MinimumLength = 5)]
    public string Fault { get; set; } = "";

    public bool Urgent { get; set; }

    public DateTime? WantedBy { get; set; }

    public IEnumerable<ValidationResult> Validate(ValidationContext validationContext)
    {
        if (Urgent && WantedBy is null)
        {
            yield return new ValidationResult("An urgent order needs a wanted-by date.", new[] { nameof(WantedBy) });
        }
        if (WantedBy is { } when && when < DateTime.UtcNow)
        {
            yield return new ValidationResult("Wanted-by is in the past.", new[] { nameof(WantedBy) });
        }
    }
}

public class AssignTechnicianForm
{
    [Range(1, int.MaxValue)]
    public int TechnicianId { get; set; }
}
