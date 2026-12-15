using System.ComponentModel.DataAnnotations.Schema;

namespace Quarry.Depot.Data.Model;

/// <summary>Root of a table-per-type hierarchy: assets, powered_tools and hand_tools share the key.</summary>
public abstract class Asset
{
    public int Id { get; set; }
    public string Name { get; set; } = "";
    public string Bay { get; set; } = "";
    public bool Retired { get; set; }
    public List<WorkOrder> WorkOrders { get; set; } = new();
}

[Table("powered_tools")]
public class PoweredTool : Asset
{
    public int Watts { get; set; }
    public int HoursSinceService { get; set; }
}

// Mapped to hand_tools by the fluent ToTable call in DepotContext, not by an attribute.
public class HandTool : Asset
{
    public string Material { get; set; } = "";
}
