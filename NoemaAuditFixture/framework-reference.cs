// Negative fixture for the framework-name rule (NM-33): an exporter line naming a framework namespace, which
// noemaaudit must refuse. The same name inside a longer identifier (MyMediatRx, Acme.Dapper) is not a hit.
var handler = compilation.GetTypeByMetadataName("MediatR.IRequestHandler`2");
var fine = new MyMediatRx(Acme.Dapper);
