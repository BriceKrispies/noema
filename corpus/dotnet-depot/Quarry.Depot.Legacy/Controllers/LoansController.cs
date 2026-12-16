using System.ComponentModel.DataAnnotations;
using System.Web.Http;
using Quarry.Depot.Legacy.Data;

namespace Quarry.Depot.Legacy.Controllers
{
    public class CheckOutRequest
    {
        [Range(1, int.MaxValue)]
        public int ToolId { get; set; }

        [Range(1, int.MaxValue)]
        public int MemberId { get; set; }
    }

    [RoutePrefix("api/v1/loans")]
    public class LoansController : ApiController
    {
        private readonly ICounterRepository _repository;
        private readonly LoanSql _sql;

        public LoansController(ICounterRepository repository, LoanSql sql)
        {
            _repository = repository;
            _sql = sql;
        }

        [HttpGet]
        [Route("")]
        public IHttpActionResult Open()
        {
            return Ok(_repository.OpenLoans());
        }

        [HttpGet]
        [Route("{id:int}", Name = "GetLoan")]
        public IHttpActionResult Get(int id)
        {
            var loan = _repository.Find(id);
            if (loan == null)
            {
                return NotFound();
            }
            return Ok(loan);
        }

        [HttpPost]
        [Route("")]
        public IHttpActionResult CheckOut([FromBody] CheckOutRequest request)
        {
            if (request == null || !ModelState.IsValid)
            {
                return BadRequest(ModelState);
            }
            var id = _repository.CheckOut(request.ToolId, request.MemberId);
            return CreatedAtRoute("GetLoan", new { id }, id);
        }

        [HttpPost]
        [Route("{id:int}/return")]
        public IHttpActionResult Return(int id)
        {
            return _repository.Return(id) ? (IHttpActionResult)Ok() : NotFound();
        }

        [HttpPost]
        [Route("~/api/v1/maintenance/close-overdue/{days:int}")]
        public IHttpActionResult CloseOverdue(int days)
        {
            return Ok(_sql.CloseOverdue(days));
        }
    }
}
