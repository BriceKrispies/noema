using System;
using System.Configuration;
using System.Linq;
using System.Reflection;
using System.Web.Http;
using System.Web.Mvc;
using Autofac;
using Autofac.Integration.WebApi;
using Quarry.Depot.Legacy.Controllers;
using Quarry.Depot.Legacy.Data;

namespace Quarry.Depot.Legacy.App_Start
{
    public static class ContainerConfig
    {
        public static IContainer Build(HttpConfiguration config)
        {
            var builder = new ContainerBuilder();

            builder.RegisterApiControllers(Assembly.GetExecutingAssembly());
            builder.RegisterWebApiFilterProvider(config);

            builder.Register(c => new LegacyDepotContext()).AsSelf().InstancePerRequest();
            builder.RegisterType<CounterRepository>().As<ICounterRepository>().InstancePerRequest();
            builder.Register(c => new LoanSql(ConfigurationManager.ConnectionStrings["LegacyDepot"].ConnectionString))
                .AsSelf()
                .SingleInstance();
            builder.RegisterType<CatalogController>().InstancePerRequest();

            var container = builder.Build();
            config.DependencyResolver = new AutofacWebApiDependencyResolver(container);

            // MVC 5 gets a resolver built from two lambdas over the same container.
            DependencyResolver.SetResolver(
                type => container.IsRegistered(type) ? container.Resolve(type) : null,
                type => Enumerable.Empty<object>());
            return container;
        }
    }
}
