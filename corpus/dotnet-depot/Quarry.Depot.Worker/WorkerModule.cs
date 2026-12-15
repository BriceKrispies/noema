using Autofac;
using MediatR;
using Quarry.Depot.Worker.Dispatch;
using Quarry.Depot.Worker.Scheduling;
using Quarry.Depot.Worker.Services;

namespace Quarry.Depot.Worker;

public class WorkerModule : Module
{
    protected override void Load(ContainerBuilder builder)
    {
        builder.RegisterType<RepairScheduler>().As<IRepairScheduler>().InstancePerLifetimeScope();

        // Lambda registration: the implementation is whatever the lambda constructs.
        builder.Register(c => new PartsSupplierClient(c.Resolve<WorkerSettings>().SupplierUrl))
            .As<IPartsSupplierClient>()
            .SingleInstance();

        // Assembly scanning: every type whose name ends in Notifier, bound to each interface it implements.
        builder.RegisterAssemblyTypes(ThisAssembly)
            .Where(t => t.Name.EndsWith("Notifier", StringComparison.Ordinal))
            .AsImplementedInterfaces();

        builder.RegisterGeneric(typeof(InMemoryOutbox<>)).As(typeof(IOutbox<>)).SingleInstance();
        builder.RegisterType<DepotDispatcher>().AsSelf();

        // A MediatR behavior added through Autofac, after Populate copied in what AddMediatR registered.
        builder.RegisterGeneric(typeof(ConsumerTimingBehavior<,>)).As(typeof(IPipelineBehavior<,>));

        // The MediatR scan skips this handler (TypeEvaluator in WorkerHost); Autofac adds it after the scanned ones.
        builder.RegisterType<BayAssignedPagerHandler>().As<INotificationHandler<BayAssigned>>();
    }
}
