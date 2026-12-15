namespace Quarry.Depot.Data.Model;

public class Technician
{
    public int Id { get; set; }
    public string Name { get; set; } = "";
    public string Badge { get; set; } = "";
    public List<Certification> Certifications { get; set; } = new();
    public List<WorkOrder> WorkOrders { get; set; } = new();
}

public class Certification
{
    public int Id { get; set; }
    public string Code { get; set; } = "";
    public List<Technician> Technicians { get; set; } = new();
}
