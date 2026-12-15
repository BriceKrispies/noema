using System;
using System.Collections.Generic;
using System.ComponentModel.DataAnnotations;
using System.ComponentModel.DataAnnotations.Schema;

namespace Quarry.Depot.Legacy.Data
{
    // Table-per-type: counter_items, loanable_tools and consumables, each mapped by ToTable in the context.
    public abstract class CounterItem
    {
        public int Id { get; set; }
        public string Name { get; set; }
        public string Bay { get; set; }
    }

    public class LoanableTool : CounterItem
    {
        public int DailyRateCents { get; set; }
        public virtual ICollection<Loan> Loans { get; set; }
    }

    public class Consumable : CounterItem
    {
        public int UnitsLeft { get; set; }
    }

    [Table("members")]
    public class Member
    {
        public int Id { get; set; }
        public string Name { get; set; }
        public virtual ICollection<Skill> Skills { get; set; }
        public virtual ICollection<Loan> Loans { get; set; }
    }

    [Table("skills")]
    public class Skill
    {
        public int Id { get; set; }
        public string Code { get; set; }
        public virtual ICollection<Member> Members { get; set; }
    }

    [Table("loans")]
    public class Loan
    {
        [Key]
        public int LoanId { get; set; }
        public int ToolId { get; set; }
        public int MemberId { get; set; }
        public DateTime OutUtc { get; set; }
        public DateTime? ReturnedUtc { get; set; }
        public virtual LoanableTool Tool { get; set; }
        public virtual Member Member { get; set; }
    }
}
