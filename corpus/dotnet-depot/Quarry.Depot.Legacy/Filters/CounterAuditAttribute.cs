using System.Web.Http.Controllers;
using System.Web.Http.Filters;
using log4net;

namespace Quarry.Depot.Legacy.Filters
{
    /// <summary>Web API 2 action filter, added globally in WebApiConfig.</summary>
    public class CounterAuditAttribute : ActionFilterAttribute
    {
        private static readonly ILog Log = LogManager.GetLogger("Counter.Audit");

        public override void OnActionExecuting(HttpActionContext actionContext)
        {
            Log.InfoFormat("-> {0} {1}", actionContext.Request.Method, actionContext.Request.RequestUri);
        }

        public override void OnActionExecuted(HttpActionExecutedContext actionExecutedContext)
        {
            if (actionExecutedContext.Exception != null)
            {
                Log.Error("action failed", actionExecutedContext.Exception);
            }
        }
    }
}
