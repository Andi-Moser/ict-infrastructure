-- Example seed script. Replace with the real course database.
-- Runs as `sa` against `master` once after each (re)creation of a container.
-- Use GO to separate batches, like in SSMS / VS Code.

IF DB_ID('M106Demo') IS NOT NULL
    DROP DATABASE M106Demo;
GO

CREATE DATABASE M106Demo;
GO

USE M106Demo;
GO

CREATE TABLE Kunde (
    KundeID  INT IDENTITY(1,1) PRIMARY KEY,
    Vorname  NVARCHAR(50) NOT NULL,
    Nachname NVARCHAR(50) NOT NULL,
    Ort      NVARCHAR(50) NULL
);
GO

INSERT INTO Kunde (Vorname, Nachname, Ort) VALUES
    (N'Anna', N'Müller', N'Luzern'),
    (N'Luca', N'Rossi',  N'Zug'),
    (N'Sara', N'Meier',  N'Sursee');
GO
