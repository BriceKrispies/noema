using Microsoft.EntityFrameworkCore;
using Quarry.Depot.Data.Model;

namespace Quarry.Depot.Data;

public class DepotContext : DbContext
{
    public DepotContext(DbContextOptions<DepotContext> options) : base(options)
    {
    }

    public DbSet<Asset> Assets => Set<Asset>();
    public DbSet<PoweredTool> PoweredTools => Set<PoweredTool>();
    public DbSet<HandTool> HandTools => Set<HandTool>();
    public DbSet<WorkOrder> WorkOrders => Set<WorkOrder>();
    public DbSet<Part> Parts => Set<Part>();
    public DbSet<Technician> Technicians { get; set; } = null!;
    public DbSet<Certification> Certifications { get; set; } = null!;

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        // Configuration only: nothing here reads or writes rows.
        modelBuilder.Entity<Asset>(asset =>
        {
            asset.UseTptMappingStrategy();
            asset.ToTable("assets");
            asset.HasKey(a => a.Id);
            asset.Property(a => a.Name).HasMaxLength(120).IsRequired();
        });
        modelBuilder.Entity<HandTool>().ToTable("hand_tools");

        modelBuilder.Entity<WorkOrder>()
            .HasOne(w => w.Asset)
            .WithMany(a => a.WorkOrders)
            .HasForeignKey(w => w.AssetId);
        modelBuilder.Entity<WorkOrder>()
            .HasOne(w => w.Technician)
            .WithMany(t => t.WorkOrders)
            .HasForeignKey(w => w.TechnicianId)
            .IsRequired(false);

        modelBuilder.Entity<Part>().HasIndex(p => p.PartNumber).IsUnique();

        modelBuilder.Entity<Technician>(t =>
        {
            t.ToTable("technicians");
            t.HasKey(x => x.Id);
            t.HasMany(x => x.Certifications)
                .WithMany(c => c.Technicians)
                .UsingEntity("technician_certifications");
        });
        modelBuilder.Entity<Certification>().ToTable("certifications");
    }
}
