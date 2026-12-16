using System.Reflection;

namespace Quarry.Depot.Worker.Jobs;

/// <summary>A unit of nightly work. The relay picks runners by the job's run-time type, not the static type at the call.</summary>
public interface IJob
{
}

/// <summary>Jobs that touch stock: the open audit runner is constrained to them.</summary>
public interface IStockJob : IJob
{
}

public interface IJobRunner<in TJob> where TJob : IJob
{
    Task RunAsync(TJob job, CancellationToken ct);
}

/// <summary>Wraps every submitted job; a filter that does not call next stops the job.</summary>
public interface IJobFilter
{
    Task RunAsync(IJob job, Func<Task> next, CancellationToken ct);
}

/// <summary>
/// The depot's in-house relay for the nightly jobs, used instead of the mediator package. Runners are kept in
/// registration order: a job runs every runner registered for its exact run-time type and every open runner whose
/// constraint it satisfies, in that order, so a runner registered twice runs twice. Filters wrap the runners, the
/// first added outermost.
/// </summary>
public sealed class JobRelay
{
    private readonly List<(Type Job, Type Runner)> _runners = new();
    private readonly List<IJobFilter> _filters = new();

    public JobRelay Runner<TJob, TRunner>() where TJob : IJob where TRunner : IJobRunner<TJob>, new()
    {
        _runners.Add((typeof(TJob), typeof(TRunner)));
        return this;
    }

    public JobRelay OpenRunner(Type openRunner)
    {
        _runners.Add((typeof(IJob), openRunner));
        return this;
    }

    public JobRelay Filter(IJobFilter filter)
    {
        _filters.Add(filter);
        return this;
    }

    public Task SubmitAsync(IJob job, CancellationToken ct)
    {
        Func<Task> run = () => RunAllAsync(job, ct);
        for (var i = _filters.Count - 1; i >= 0; i--)
        {
            var filter = _filters[i];
            var inner = run;
            run = () => filter.RunAsync(job, inner, ct);
        }
        return run();
    }

    private async Task RunAllAsync(IJob job, CancellationToken ct)
    {
        var type = job.GetType();
        foreach (var (key, runner) in _runners)
        {
            Type? closed = null;
            if (!runner.IsGenericTypeDefinition)
            {
                closed = key == type ? runner : null;
            }
            else
            {
                try
                {
                    closed = runner.MakeGenericType(type);
                }
                catch (ArgumentException)
                {
                    // The job does not satisfy the open runner's constraint.
                }
            }
            if (closed is null)
            {
                continue;
            }
            var instance = Activator.CreateInstance(closed)!;
            await (Task)closed.GetMethod(nameof(IJobRunner<IJob>.RunAsync))!.Invoke(instance, new object[] { job, ct })!;
        }
    }
}

/// <summary>Marks a method that runs when a signal of this topic is raised. A topic is a verb and a path, matched as a route.</summary>
[AttributeUsage(AttributeTargets.Method, AllowMultiple = true)]
public sealed class OnSignalAttribute : Attribute
{
    public OnSignalAttribute(string topic) => Topic = topic;

    public string Topic { get; }
}

/// <summary>Raises a signal by topic: every method of the targets whose topic matches runs.</summary>
public sealed class SignalBoard
{
    private readonly object[] _targets;

    public SignalBoard(params object[] targets) => _targets = targets;

    public void Raise(string topic)
    {
        foreach (var target in _targets)
        {
            foreach (var method in target.GetType().GetMethods())
            {
                if (method.GetCustomAttributes<OnSignalAttribute>().Any(a => TopicMatches(a.Topic, topic)))
                {
                    method.Invoke(target, null);
                }
            }
        }
    }

    private static bool TopicMatches(string template, string topic)
    {
        var t = template.Split('/');
        var s = topic.Split('/');
        return t.Length == s.Length && t.Zip(s).All(p => p.First == p.Second || p.First.StartsWith('{'));
    }
}
