-- SQL Server dialect: [bracket] identifiers, TOP, GO batch separator
SELECT TOP 10 [UserID], [UserName], [Email]
FROM [dbo].[Users]
WHERE [Active] = 1
ORDER BY [UserName];

GO

INSERT INTO [dbo].[AuditLog] ([Action], [UserID], [Timestamp])
VALUES ('LOGIN', 42, '2024-06-15T10:30:00');

GO

UPDATE [dbo].[Users]
SET [LastLogin] = '2024-06-15T10:30:00'
WHERE [UserID] = 42;

DELETE FROM [dbo].[Sessions]
WHERE [ExpiresAt] < '2024-01-01';
