using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;

namespace Quarry.Depot.Web.Filters;

/// <summary>Applied per controller: short-circuits with 401 unless the X-Depot-Key header matches Depot:ApiKey.</summary>
[AttributeUsage(AttributeTargets.Class | AttributeTargets.Method)]
public sealed class RequireDepotKeyAttribute : ActionFilterAttribute
{
    public const string HeaderName = "X-Depot-Key";

    public override async Task OnActionExecutionAsync(ActionExecutingContext context, ActionExecutionDelegate next)
    {
        var config = context.HttpContext.RequestServices.GetRequiredService<IConfiguration>();
        var expected = config["Depot:ApiKey"];
        if (expected is null || context.HttpContext.Request.Headers[HeaderName] != expected)
        {
            context.Result = new UnauthorizedResult();
            return;
        }
        await next();
    }
}
