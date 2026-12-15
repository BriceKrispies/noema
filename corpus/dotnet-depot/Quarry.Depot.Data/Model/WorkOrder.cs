using System.ComponentModel.DataAnnotations;
using System.ComponentModel.DataAnnotations.Schema;

namespace Quarry.Depot.Data.Model;

public enum WorkOrderStatus
{
    Open = 0,
    InProgress = 1,
    Closed = 2,
    Archived = 3,
}

[Table("work_orders")]
public class WorkOrder
{
    [Key]
    public int Id { get; set; }

    public int AssetId { get; set; }
    public Asset Asset { get; set; } = null!;

    public int? TechnicianId { get; set; }
    public Technician? Technician { get; set; }

    [MaxLength(400)]
    public string Fault { get; set; } = "";

    public WorkOrderStatus Status { get; set; }
    public DateTime OpenedUtc { get; set; }

    // Many-to-many with Part through the implicit join table EF names by convention.
    public List<Part> Parts { get; set; } = new();
}

[Table("parts")]
public class Part
{
    public int Id { get; set; }
    public string PartNumber { get; set; } = "";
    public int OnHand { get; set; }
    public int ReorderLevel { get; set; }
    public List<WorkOrder> WorkOrders { get; set; } = new();
}
