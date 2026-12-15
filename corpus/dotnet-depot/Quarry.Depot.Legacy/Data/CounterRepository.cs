using System;
using System.Collections.Generic;
using System.Data;
using System.Data.Entity;
using System.Data.SqlClient;
using System.Linq;
using log4net;

namespace Quarry.Depot.Legacy.Data
{
    public interface ICounterRepository
    {
        IList<Loan> OpenLoans();
        Loan Find(int loanId);
        int CheckOut(int toolId, int memberId);
        bool Return(int loanId);
        int OpenLoanCount();
    }

    public class CounterRepository : ICounterRepository
    {
        private static readonly ILog Log = LogManager.GetLogger(typeof(CounterRepository));
        private readonly LegacyDepotContext _db;

        public CounterRepository(LegacyDepotContext db)
        {
            _db = db;
        }

        public IList<Loan> OpenLoans()
        {
            // One string include path and one lambda include.
            return _db.Loans
                .Include("Tool")
                .Include(l => l.Member.Skills)
                .Where(l => l.ReturnedUtc == null)
                .OrderBy(l => l.OutUtc)
                .ToList();
        }

        public Loan Find(int loanId)
        {
            return _db.Loans.Find(loanId);
        }

        public int CheckOut(int toolId, int memberId)
        {
            var loan = new Loan { ToolId = toolId, MemberId = memberId, OutUtc = DateTime.UtcNow };
            _db.Loans.Add(loan);
            try
            {
                _db.SaveChanges();
            }
            catch (System.Data.Entity.Infrastructure.DbUpdateException ex)
            {
                Log.Error("check-out failed for tool " + toolId, ex);
                throw;
            }
            return loan.LoanId;
        }

        public bool Return(int loanId)
        {
            var loan = _db.Loans.Find(loanId);
            if (loan == null || loan.ReturnedUtc != null)
            {
                return false;
            }
            loan.ReturnedUtc = DateTime.UtcNow;
            _db.SaveChanges();
            return true;
        }

        public int OpenLoanCount()
        {
            return _db.Database.SqlQuery<int>("SELECT COUNT(*) FROM loans WHERE ReturnedUtc IS NULL").Single();
        }
    }

    /// <summary>Plain ADO.NET on System.Data.SqlClient, beside EF6.</summary>
    public class LoanSql
    {
        private static readonly ILog Log = LogManager.GetLogger(typeof(LoanSql));
        private readonly string _connectionString;

        public LoanSql(string connectionString)
        {
            _connectionString = connectionString;
        }

        public int CloseOverdue(int days)
        {
            using (var conn = new SqlConnection(_connectionString))
            using (var cmd = new SqlCommand("dbo.usp_close_overdue_loans", conn))
            {
                cmd.CommandType = CommandType.StoredProcedure;
                cmd.Parameters.AddWithValue("@days", days);
                conn.Open();
                return cmd.ExecuteNonQuery();
            }
        }

        public IList<string> MembersWithSkill(string skillCode)
        {
            var names = new List<string>();
            try
            {
                using (var conn = new SqlConnection(_connectionString))
                using (var cmd = conn.CreateCommand())
                {
                    cmd.CommandText = "SELECT m.Name FROM members m JOIN member_skills ms ON ms.MemberId = m.Id "
                        + "JOIN skills s ON s.Id = ms.SkillId WHERE s.Code = @code";
                    cmd.Parameters.AddWithValue("@code", skillCode);
                    conn.Open();
                    using (var reader = cmd.ExecuteReader())
                    {
                        while (reader.Read())
                        {
                            names.Add(reader.GetString(0));
                        }
                    }
                }
            }
            catch (SqlException ex)
            {
                Log.Warn("skill lookup failed: " + skillCode, ex);
            }
            return names;
        }

        public void Touch(string table, int id)
        {
            // Deliberately dynamic: the table name is a parameter, so the statement is unknown.
            using (var conn = new SqlConnection(_connectionString))
            using (var cmd = new SqlCommand(string.Format("UPDATE {0} SET Touched = GETUTCDATE() WHERE Id = @id", table), conn))
            {
                cmd.Parameters.AddWithValue("@id", id);
                conn.Open();
                try
                {
                    cmd.ExecuteNonQuery();
                }
                catch (SqlException)
                {
                }
            }
        }
    }
}
