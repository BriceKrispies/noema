using MediatR;

namespace Quarry.Depot.Web.Mediator;

public static class MediatorRegistration
{
    // Registration order is pipeline order: the first behavior registered is the outermost.
    public static IServiceCollection AddDepotMediator(this IServiceCollection services)
    {
        services.AddMediatR(cfg =>
        {
            cfg.RegisterServicesFromAssemblyContaining<OpenWorkOrder>();
            cfg.AddOpenBehavior(typeof(LoggingBehavior<,>));
            cfg.AddOpenBehavior(typeof(ValidationBehavior<,>));
            cfg.AddBehavior<IPipelineBehavior<OpenWorkOrder, int>, OpenWorkOrderThrottleBehavior>();
            cfg.AddOpenRequestPreProcessor(typeof(StampRequestPreProcessor<>));
            cfg.AddRequestPostProcessor<MediatR.Pipeline.IRequestPostProcessor<CloseWorkOrder, bool>, CloseWorkOrderPostProcessor>();
        });

        // Outside AddMediatR, so after everything it registers: the innermost behavior.
        services.AddTransient(typeof(IPipelineBehavior<,>), typeof(TransactionBehavior<,>));

        // Both are also found by the assembly scan above: each is registered twice.
        services.AddTransient(typeof(INotificationHandler<>), typeof(NotificationJournal<>));
        services.AddTransient<INotificationHandler<AssetRetired>, AssetRetiredHandler>();
        return services;
    }
}
