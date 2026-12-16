using System;
using System.Web;
using System.Web.Http;
using System.Web.Mvc;
using System.Web.Routing;
using log4net;
using Quarry.Depot.Legacy.App_Start;

namespace Quarry.Depot.Legacy
{
    // The host calls Application_Start and Application_Error by name: nothing in the code does.
    public class CounterApplication : HttpApplication
    {
        private static readonly ILog Log = LogManager.GetLogger(typeof(CounterApplication));

        protected void Application_Start()
        {
            AreaRegistration.RegisterAllAreas();
            GlobalConfiguration.Configure(WebApiConfig.Register);
            RouteConfig.RegisterRoutes(RouteTable.Routes);
            ContainerConfig.Build(GlobalConfiguration.Configuration);
            Log.Info("counter site started");
        }

        protected void Application_Error(object sender, EventArgs e)
        {
            var error = Server.GetLastError();
            Log.Error("unhandled request error", error);
        }
    }
}
