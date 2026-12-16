using System.Configuration;
using System.Web;
using Newtonsoft.Json;

namespace Quarry.Depot.Kiosk.Handlers
{
    // Registered in Web.config (queue.ashx); the kiosk screen polls it.
    public class QueueStatusHandler : IHttpHandler
    {
        public bool IsReusable
        {
            get { return true; }
        }

        public void ProcessRequest(HttpContext context)
        {
            var bay = ConfigurationManager.AppSettings["Kiosk:Bay"];
            int max;
            if (!int.TryParse(ConfigurationManager.AppSettings["Kiosk:MaxQueue"], out max)) max = 10;
            var waiting = QueueSlots.Waiting(context.Request.QueryString["n"], max);
            context.Response.ContentType = "application/json";
#if DEBUG
            context.Response.AddHeader("X-Kiosk-Debug", "1");
#endif
            context.Response.Write(JsonConvert.SerializeObject(new { bay, waiting, full = waiting >= max }));
        }
    }
}
