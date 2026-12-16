using System.Collections.Generic;
using System.Web.Http;
using Quarry.Depot.Legacy.Data;

namespace Quarry.Depot.Legacy.Controllers
{
    // No attributes: reached through the DefaultApi route (api/{controller}/{id}); the verb comes from the method name.
    public class CountersController : ApiController
    {
        private readonly ICounterRepository _repository;
        private readonly LoanSql _sql;

        public CountersController(ICounterRepository repository, LoanSql sql)
        {
            _repository = repository;
            _sql = sql;
        }

        public IEnumerable<string> Get()
        {
            return new[] { "open-loans:" + _repository.OpenLoanCount() };
        }

        public IHttpActionResult Get(int id)
        {
            var loan = _repository.Find(id);
            return loan == null ? (IHttpActionResult)NotFound() : Ok(loan.OutUtc);
        }

        public IHttpActionResult Put(int id, [FromBody] string table)
        {
            _sql.Touch(table, id);
            return Ok();
        }

        [AcceptVerbs("PATCH")]
        public IHttpActionResult Skilled(string code)
        {
            return Ok(_sql.MembersWithSkill(code));
        }
    }
}
