namespace Quarry.Depot.Kiosk.Handlers
{
    public static class QueueSlots
    {
        // A missing or malformed count is an empty queue; a count over the cap is the cap.
        public static int Waiting(string raw, int max)
        {
            int n;
            if (!int.TryParse(raw, out n) || n < 0) return 0;
            return n > max ? max : n;
        }
    }
}
