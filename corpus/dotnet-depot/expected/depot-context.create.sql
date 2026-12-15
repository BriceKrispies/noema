-- EF Core 10.0.0 runtime model of Quarry.Depot.Data.DepotContext (SQL Server provider), from DbContext.Database.GenerateCreateScript().
CREATE TABLE [assets] (
    [Id] int NOT NULL IDENTITY,
    [Name] nvarchar(120) NOT NULL,
    [Bay] nvarchar(max) NOT NULL,
    [Retired] bit NOT NULL,
    CONSTRAINT [PK_assets] PRIMARY KEY ([Id])
);
GO


CREATE TABLE [certifications] (
    [Id] int NOT NULL IDENTITY,
    [Code] nvarchar(max) NOT NULL,
    CONSTRAINT [PK_certifications] PRIMARY KEY ([Id])
);
GO


CREATE TABLE [parts] (
    [Id] int NOT NULL IDENTITY,
    [PartNumber] nvarchar(450) NOT NULL,
    [OnHand] int NOT NULL,
    [ReorderLevel] int NOT NULL,
    CONSTRAINT [PK_parts] PRIMARY KEY ([Id])
);
GO


CREATE TABLE [technicians] (
    [Id] int NOT NULL IDENTITY,
    [Name] nvarchar(max) NOT NULL,
    [Badge] nvarchar(max) NOT NULL,
    CONSTRAINT [PK_technicians] PRIMARY KEY ([Id])
);
GO


CREATE TABLE [hand_tools] (
    [Id] int NOT NULL,
    [Material] nvarchar(max) NOT NULL,
    CONSTRAINT [PK_hand_tools] PRIMARY KEY ([Id]),
    CONSTRAINT [FK_hand_tools_assets_Id] FOREIGN KEY ([Id]) REFERENCES [assets] ([Id]) ON DELETE CASCADE
);
GO


CREATE TABLE [powered_tools] (
    [Id] int NOT NULL,
    [Watts] int NOT NULL,
    [HoursSinceService] int NOT NULL,
    CONSTRAINT [PK_powered_tools] PRIMARY KEY ([Id]),
    CONSTRAINT [FK_powered_tools_assets_Id] FOREIGN KEY ([Id]) REFERENCES [assets] ([Id]) ON DELETE CASCADE
);
GO


CREATE TABLE [technician_certifications] (
    [CertificationsId] int NOT NULL,
    [TechniciansId] int NOT NULL,
    CONSTRAINT [PK_technician_certifications] PRIMARY KEY ([CertificationsId], [TechniciansId]),
    CONSTRAINT [FK_technician_certifications_certifications_CertificationsId] FOREIGN KEY ([CertificationsId]) REFERENCES [certifications] ([Id]) ON DELETE CASCADE,
    CONSTRAINT [FK_technician_certifications_technicians_TechniciansId] FOREIGN KEY ([TechniciansId]) REFERENCES [technicians] ([Id]) ON DELETE CASCADE
);
GO


CREATE TABLE [work_orders] (
    [Id] int NOT NULL IDENTITY,
    [AssetId] int NOT NULL,
    [TechnicianId] int NULL,
    [Fault] nvarchar(400) NOT NULL,
    [Status] int NOT NULL,
    [OpenedUtc] datetime2 NOT NULL,
    CONSTRAINT [PK_work_orders] PRIMARY KEY ([Id]),
    CONSTRAINT [FK_work_orders_assets_AssetId] FOREIGN KEY ([AssetId]) REFERENCES [assets] ([Id]) ON DELETE CASCADE,
    CONSTRAINT [FK_work_orders_technicians_TechnicianId] FOREIGN KEY ([TechnicianId]) REFERENCES [technicians] ([Id])
);
GO


CREATE TABLE [PartWorkOrder] (
    [PartsId] int NOT NULL,
    [WorkOrdersId] int NOT NULL,
    CONSTRAINT [PK_PartWorkOrder] PRIMARY KEY ([PartsId], [WorkOrdersId]),
    CONSTRAINT [FK_PartWorkOrder_parts_PartsId] FOREIGN KEY ([PartsId]) REFERENCES [parts] ([Id]) ON DELETE CASCADE,
    CONSTRAINT [FK_PartWorkOrder_work_orders_WorkOrdersId] FOREIGN KEY ([WorkOrdersId]) REFERENCES [work_orders] ([Id]) ON DELETE CASCADE
);
GO


CREATE UNIQUE INDEX [IX_parts_PartNumber] ON [parts] ([PartNumber]);
GO


CREATE INDEX [IX_PartWorkOrder_WorkOrdersId] ON [PartWorkOrder] ([WorkOrdersId]);
GO


CREATE INDEX [IX_technician_certifications_TechniciansId] ON [technician_certifications] ([TechniciansId]);
GO


CREATE INDEX [IX_work_orders_AssetId] ON [work_orders] ([AssetId]);
GO


CREATE INDEX [IX_work_orders_TechnicianId] ON [work_orders] ([TechnicianId]);
GO



