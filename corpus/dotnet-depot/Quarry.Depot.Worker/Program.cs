using Autofac;
using Autofac.Extensions.DependencyInjection;
using MassTransit;
using Microsoft.Extensions.DependencyInjection;
using Quarry.Depot.Worker.Consumers;
using Quarry.Depot.Worker.Dispatch;
using Quarry.Depot.Worker.Scheduling;
using Serilog;

namespace Quarry.Depot.Worker;

internal static class Program
{
    private static async Task<int> Main(string[] args)
    {
        Log.Logger = new LoggerConfiguration().MinimumLevel.Debug().WriteTo.Console().CreateLogger();
        await using var container = WorkerHost.BuildContainer(WorkerSettings.Load());

        var bus = container.Resolve<IBusControl>();
        await bus.StartAsync();
        try
        {
            await using var scope = container.BeginLifetimeScope();
            await scope.Resolve<DepotDispatcher>().RunOnceAsync(args.Contains("--count"), CancellationToken.None);
            if (args.Contains("--nightly"))
            {
                await Jobs.NightlyJobs.RunAsync(args, DateTime.Now.Hour, CancellationToken.None);
            }
            return 0;
        }
        catch (Exception ex)
        {
            Log.Error(ex, "Depot worker run failed");
            return 1;
        }
        finally
        {
            await bus.StopAsync();
            await Log.CloseAndFlushAsync();
        }
    }
}

public static class WorkerHost
{
    public static IContainer BuildContainer(WorkerSettings settings)
    {
        var services = new ServiceCollection();
        services.AddLogging(logging => logging.AddSerilog(dispose: true));
        services.AddMediatR(cfg =>
        {
            cfg.RegisterServicesFromAssemblyContaining<WorkerModule>();
            cfg.TypeEvaluator = type => type != typeof(BayAssignedPagerHandler);
            cfg.NotificationPublisherType = typeof(ContinueOnErrorPublisher);
        });
        services.AddMassTransit(bus =>
        {
            // Every consumer in this assembly by scanning, except the command consumer, which gets its own queue name.
            bus.AddConsumers(type => type != typeof(ReorderPartsConsumer), typeof(WorkerModule).Assembly);
            bus.AddConsumer<ReorderPartsConsumer>().Endpoint(e => e.Name = settings.ReorderQueue);
            bus.UsingInMemory((context, cfg) => cfg.ConfigureEndpoints(context));
        });

        var builder = new ContainerBuilder();
        builder.Populate(services);
        builder.RegisterInstance(settings);
        builder.RegisterModule<WorkerModule>();
        return builder.Build();
    }
}
