using Microsoft.AspNetCore.Mvc.Filters;

namespace Quarry.Depot.Web.Filters;

/// <summary>Global filter (Program.cs): runs around every MVC action.</summary>
public class AuditActionFilter : IActionFilter
{
    private readonly ILogger<AuditActionFilter> _log;

    public AuditActionFilter(ILogger<AuditActionFilter> log) => _log = log;

    public void OnActionExecuting(ActionExecutingContext context) =>
        _log.LogInformation("-> {Action}", context.ActionDescriptor.DisplayName);

    public void OnActionExecuted(ActionExecutedContext context)
    {
        if (context.Exception is not null && !context.ExceptionHandled)
        {
            _log.LogError(context.Exception, "<- {Action} threw", context.ActionDescriptor.DisplayName);
        }
    }
}
