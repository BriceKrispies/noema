using Microsoft.AspNetCore.Mvc;
using Quarry.Depot.Web.Diagnostics;
using Quarry.Depot.Web.Services;

namespace Quarry.Depot.Web.Controllers;

// No attribute routes: reached only through the "default" conventional route in Program.cs.
public class HomeController : Controller
{
    private readonly IPartsCatalog _catalog;
    private readonly ReportPluginLoader _plugins;

    public HomeController(IPartsCatalog catalog, ReportPluginLoader plugins)
    {
        _catalog = catalog;
        _plugins = plugins;
    }

    public IActionResult Index() => Content("Quarry Depot");

    public IActionResult Shortages()
    {
        var rows = _catalog.Shortages().ToList();
        return Content(ReportPluginLoader.Summary(rows) + "\n" + _plugins.Render(rows), "text/plain");
    }

    [NonAction]
    public string Banner() => "not an action";
}
