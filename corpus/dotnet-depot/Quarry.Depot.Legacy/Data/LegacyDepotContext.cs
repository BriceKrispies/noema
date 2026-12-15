using System.Data.Entity;

namespace Quarry.Depot.Legacy.Data
{
    public class LegacyDepotContext : DbContext
    {
        public LegacyDepotContext() : base("name=LegacyDepot")
        {
        }

        public DbSet<CounterItem> Items { get; set; }
        public DbSet<Member> Members { get; set; }
        public DbSet<Skill> Skills { get; set; }
        public DbSet<Loan> Loans { get; set; }

        protected override void OnModelCreating(DbModelBuilder modelBuilder)
        {
            modelBuilder.Entity<CounterItem>().ToTable("counter_items");
            modelBuilder.Entity<LoanableTool>().ToTable("loanable_tools");
            modelBuilder.Entity<Consumable>().ToTable("consumables");

            modelBuilder.Entity<Member>()
                .HasMany(m => m.Skills)
                .WithMany(s => s.Members)
                .Map(m =>
                {
                    m.ToTable("member_skills");
                    m.MapLeftKey("MemberId");
                    m.MapRightKey("SkillId");
                });

            modelBuilder.Entity<Loan>()
                .HasRequired(l => l.Tool)
                .WithMany(t => t.Loans)
                .HasForeignKey(l => l.ToolId);
            modelBuilder.Entity<Loan>()
                .HasRequired(l => l.Member)
                .WithMany(m => m.Loans)
                .HasForeignKey(l => l.MemberId);
        }
    }
}
