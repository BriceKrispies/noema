using Microsoft.EntityFrameworkCore;

namespace Quarry.Depot.Data;

public interface IRepository<T> where T : class
{
    Task<T?> FindAsync(int id, CancellationToken ct);
    Task AddAsync(T entity, CancellationToken ct);
}

/// <summary>Registered once as an open generic; every closed IRepository&lt;T&gt; resolves here.</summary>
public class EfRepository<T> : IRepository<T> where T : class
{
    private readonly DepotContext _db;

    public EfRepository(DepotContext db) => _db = db;

    public async Task<T?> FindAsync(int id, CancellationToken ct) => await _db.Set<T>().FindAsync(new object[] { id }, ct);

    public async Task AddAsync(T entity, CancellationToken ct)
    {
        _db.Set<T>().Add(entity);
        await _db.SaveChangesAsync(ct);
    }
}
