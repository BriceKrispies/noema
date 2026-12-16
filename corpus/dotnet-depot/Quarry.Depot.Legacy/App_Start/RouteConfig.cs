using System.Web.Http;
using System.Web.Mvc;
using System.Web.Routing;
using Quarry.Depot.Legacy.Filters;

namespace Quarry.Depot.Legacy.App_Start
{
    public static class RouteConfig
    {
        // MVC 5 conventional routes.
        public static void RegisterRoutes(RouteCollection routes)
        {
            routes.IgnoreRoute("{resource}.axd/{*pathInfo}");
            routes.MapRoute(
                name: "CatalogByBay",
                url: "bay/{bay}",
                defaults: new { controller = "Catalog", action = "Bay" });
            routes.MapRoute(
                name: "Default",
                url: "{controller}/{action}/{id}",
                defaults: new { controller = "Catalog", action = "Index", id = UrlParameter.Optional });
        }
    }

    public static class WebApiConfig
    {
        // Web API 2: attribute routes first, then the conventional api/{controller}/{id} table.
        public static void Register(HttpConfiguration config)
        {
            config.MapHttpAttributeRoutes();
            config.Routes.MapHttpRoute(
                name: "DefaultApi",
                routeTemplate: "api/{controller}/{id}",
                defaults: new { id = RouteParameter.Optional });
            config.Filters.Add(new CounterAuditAttribute());
        }
    }
}
