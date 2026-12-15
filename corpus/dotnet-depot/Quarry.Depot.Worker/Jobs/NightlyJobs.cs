using System.Diagnostics;

namespace Quarry.Depot.Worker.Jobs;

public record RecountBin(string Bin) : IStockJob;

public record PurgeOutbox(int OlderThanDays) : IJob;

/// <summary>Submitted, but no runner is registered for it: only the filters run.</summary>
public record RotateLogs : IJob;

public class RecountBinRunner : IJobRunner<RecountBin>
{
    public Task RunAsync(RecountBin job, CancellationToken ct) => Task.CompletedTask;
}

public class PurgeOutboxRunner : IJobRunner<PurgeOutbox>
{
    public Task RunAsync(PurgeOutbox job, CancellationToken ct) => Task.Delay(job.OlderThanDays, ct);
}

/// <summary>Open runner: closed over every stock job, never over PurgeOutbox.</summary>
public class StockAuditRunner<TJob> : IJobRunner<TJob> where TJob : IStockJob
{
    public Task RunAsync(TJob job, CancellationToken ct) => Task.CompletedTask;
}

/// <summary>Registered nowhere: it never runs.</summary>
public class ArchiveRunner : IJobRunner<PurgeOutbox>
{
    public Task RunAsync(PurgeOutbox job, CancellationToken ct) => Task.CompletedTask;
}

public class TimingFilter : IJobFilter
{
    public TimeSpan Last { get; private set; }

    public async Task RunAsync(IJob job, Func<Task> next, CancellationToken ct)
    {
        var watch = Stopwatch.StartNew();
        await next();
        Last = watch.Elapsed;
    }
}

/// <summary>Stops every job between one and five in the morning.</summary>
public class QuietHoursFilter : IJobFilter
{
    private readonly int _hour;

    public QuietHoursFilter(int hour) => _hour = hour;

    public Task RunAsync(IJob job, Func<Task> next, CancellationToken ct) => _hour is >= 1 and < 5 ? Task.CompletedTask : next();
}

public class BinSignals
{
    public int Recounts { get; private set; }

    [OnSignal("SIGNAL /bins/{bin}/recounted")]
    public void Recounted() => Recounts++;

    [OnSignal("SIGNAL /outbox/purged")]
    public void Purged() => Recounts = 0;

    /// <summary>No one raises this topic.</summary>
    [OnSignal("SIGNAL /bins/{bin}/emptied")]
    public void Emptied() => Recounts = 0;
}

/// <summary>The nightly pass: wired and run on the in-house relay, not on the mediator package.</summary>
public static class NightlyJobs
{
    public static async Task RunAsync(string[] bins, int hour, CancellationToken ct)
    {
        var relay = new JobRelay()
            .Filter(new TimingFilter())
            .Filter(new QuietHoursFilter(hour))
            .Runner<RecountBin, RecountBinRunner>()
            .Runner<PurgeOutbox, PurgeOutboxRunner>()
            .OpenRunner(typeof(StockAuditRunner<>))
            .Runner<RecountBin, RecountBinRunner>();
        var board = new SignalBoard(new BinSignals());

        foreach (var bin in bins)
        {
            await relay.SubmitAsync(new RecountBin(bin), ct);
            board.Raise($"SIGNAL /bins/{bin}/recounted");
        }

        // Static type IJob; the relay sees the run-time PurgeOutbox.
        IJob purge = new PurgeOutbox(30);
        await relay.SubmitAsync(purge, ct);
        board.Raise("SIGNAL /outbox/purged");

        await relay.SubmitAsync(new RotateLogs(), ct);
    }
}
