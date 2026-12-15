using System.Configuration;
using System.Linq;
using System.Web.Mvc;
using Quarry.Depot.Legacy.Data;

namespace Quarry.Depot.Legacy.Controllers
{
    // MVC 5, conventional routes only (RouteConfig).
    public class CatalogController : Controller
    {
        private readonly LegacyDepotContext _db;

        public CatalogController(LegacyDepotContext db)
        {
            _db = db;
        }

        public ActionResult Index(int page = 0)
        {
            var pageSize = int.Parse(ConfigurationManager.AppSettings["Counter:PageSize"]);
            var showRetired = bool.Parse(ConfigurationManager.AppSettings["Counter:ShowRetired"] ?? "false");
            var items = _db.Items
                .OrderBy(i => i.Name)
                .Skip(page * pageSize)
                .Take(pageSize)
                .Select(i => i.Name)
                .ToList();
            return Json(new { showRetired, items }, JsonRequestBehavior.AllowGet);
        }

        public ActionResult Bay(string bay)
        {
            return Json(_db.Items.Where(i => i.Bay == bay).Select(i => i.Name).ToList(), JsonRequestBehavior.AllowGet);
        }

        [HttpPost]
        [ValidateAntiForgeryToken]
        public ActionResult Restock(int id, int units)
        {
            var item = _db.Items.OfType<Consumable>().SingleOrDefault(c => c.Id == id);
            if (item == null)
            {
                return HttpNotFound();
            }
            item.UnitsLeft += units;
            _db.SaveChanges();
            return RedirectToAction("Index");
        }
    }
}
