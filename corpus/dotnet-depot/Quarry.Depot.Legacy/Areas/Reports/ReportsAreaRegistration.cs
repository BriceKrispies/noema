using System.Web.Mvc;

namespace Quarry.Depot.Legacy.Areas.Reports
{
    // Found by AreaRegistration.RegisterAllAreas through reflection over the loaded assemblies.
    public class ReportsAreaRegistration : AreaRegistration
    {
        public override string AreaName
        {
            get { return "Reports"; }
        }

        public override void RegisterArea(AreaRegistrationContext context)
        {
            context.MapRoute(
                "Reports_default",
                "reports/{controller}/{action}/{id}",
                new { controller = "Summary", action = "Index", id = UrlParameter.Optional });
        }
    }
}
