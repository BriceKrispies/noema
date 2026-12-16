using System.Diagnostics;
using MediatR;

namespace Quarry.Depot.Web.Mediator;

/// <summary>Open behavior for every request; registered first, so it is the outermost of the depot's own behaviors.</summary>
public class LoggingBehavior<TRequest, TResponse> : IPipelineBehavior<TRequest, TResponse> where TRequest : notnull
{
    private readonly ILogger<LoggingBehavior<TRequest, TResponse>> _log;

    public LoggingBehavior(ILogger<LoggingBehavior<TRequest, TResponse>> log) => _log = log;

    public async Task<TResponse> Handle(TRequest request, RequestHandlerDelegate<TResponse> next, CancellationToken ct)
    {
        var watch = Stopwatch.StartNew();
        _log.LogDebug("Handling {Request}", typeof(TRequest).Name);
        try
        {
            return await next();
        }
        catch (Exception ex)
        {
            _log.LogError(ex, "{Request} failed", typeof(TRequest).Name);
            throw;
        }
        finally
        {
            _log.LogInformation("{Request} took {Elapsed} ms", typeof(TRequest).Name, watch.ElapsedMilliseconds);
        }
    }
}
