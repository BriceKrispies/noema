using System.Configuration;
using System.Linq;
using System.Web.Mvc;
using log4net;
using Quarry.Depot.Legacy.Data;

namespace Quarry.Depot.Legacy.Areas.Reports.Controllers
{
    public class SummaryController : Controller
    {
        private static readonly ILog Log = LogManager.GetLogger(typeof(SummaryController));

        public ActionResult Index()
        {
            if (ConfigurationManager.AppSettings["Counter:ReportsEnabled"] != "true")
            {
                Log.Warn("reports requested while disabled");
                return new HttpStatusCodeResult(404);
            }

            using (var db = new LegacyDepotContext())
            {
                var byBay = db.Items
                    .GroupBy(i => i.Bay)
                    .Select(g => new { Bay = g.Key, Count = g.Count() })
                    .ToList();
                Log.DebugFormat("summary over {0} bays", byBay.Count);
                return Json(byBay, JsonRequestBehavior.AllowGet);
            }
        }
    }
}
