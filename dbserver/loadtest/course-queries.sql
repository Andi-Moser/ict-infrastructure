-- =============================================================================
-- M106 course queries for the load test (loadtest.py)
--
-- Source: https://m106.ict-bz.ch (theory and exercises), scanned 2026-11-05.
-- Where the course gives a solution, it is used as is. Where it doesn't,
-- the query is marked with "@generated" and written to the best of our
-- knowledge of the WideWorldImporters (WWI) and Northwind databases.
--
-- File format (read by loadtest.py):
--   -- @exercise <name>       starts an exercise (one DB connection each)
--   -- @source <url>          course page (documentation only)
--   -- @database <name>       database the connection starts in (default master)
--   -- @step <name>           starts a step; the runner pauses between steps
--   -- @expect ok|error|any   ok (default): must succeed, error: must fail,
--                             any: result is only recorded
--   -- @log                   write the first result row into the report
--   -- @generated             no solution in the course, written for the test
--   -- @include <file>        run another SQL file (relative to this file)
--   GO                        batch separator, like in VS Code
--
-- Steps marked "Testvorbereitung" or "Aufräumen" are not part of the course.
-- They make the script repeatable: every loop leaves WWI as it found it.
-- =============================================================================


-- =============================================================================
-- @exercise 00 Umgebung prüfen
-- @source https://m106.ict-bz.ch/infrastruktur-und-tools
-- =============================================================================

-- @step Server-Informationen
-- @log
SELECT
    CAST(SERVERPROPERTY('ProductVersion') AS nvarchar(30)) AS Version,
    CAST(SERVERPROPERTY('Edition') AS nvarchar(60))        AS Edition,
    CAST(SERVERPROPERTY('Collation') AS nvarchar(60))      AS Collation,
    @@LANGUAGE                                             AS Sprache;
GO

-- @step WideWorldImporters ist vorhanden
-- @log
SELECT COUNT(*) AS AnzahlBestellungen FROM WideWorldImporters.Sales.Orders;
GO

-- @step Deutsches Datumsformat (zeigt, ob die Sprache der Kursumgebung entspricht)
-- @expect any
-- @log
SELECT CONVERT(date, '31.12.2024') AS DeutschesDatum;
GO


-- =============================================================================
-- @exercise 01 Tag 1 · DDL Theorie (CREATE, ALTER, DROP, TRUNCATE, Schlüssel)
-- @source https://m106.ict-bz.ch/tag-1/ddl
-- =============================================================================

-- @step Testvorbereitung: Datenbank m106 entfernen
USE master;
IF DB_ID('m106') IS NOT NULL
BEGIN
    ALTER DATABASE m106 SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE m106;
END
GO

-- @step CREATE: Datenbank erstellen
USE master;
CREATE DATABASE m106;
GO

-- @step CREATE: Schema erstellen
USE m106;
GO
CREATE SCHEMA verkauf;
GO

-- @step CREATE: Tabellen kunden und bestellungen
CREATE TABLE verkauf.kunden (
    kundenid INT IDENTITY(1,1),
    vorname VARCHAR(30),
    nachname VARCHAR(30)
);
CREATE TABLE verkauf.bestellungen (
    bestellid INT IDENTITY(1,1),
    bestelldatum DATE,
    kundenid INT
);
GO

-- @step CREATE: sp_columns
EXEC sp_columns @table_name = N'kunden',  @table_owner = N'verkauf';
GO

-- @step ALTER: Spalte hinzufügen
ALTER TABLE verkauf.bestellungen ADD bestellwert DECIMAL(10,2);
EXEC sp_columns @table_name = N'bestellungen',  @table_owner = N'verkauf';
GO

-- @step ALTER: Spalte umbenennen
EXEC sp_rename 'verkauf.bestellungen.bestellwert', 'bestellbetrag', 'COLUMN';
GO

-- @step ALTER: Länge und Datentyp ändern
ALTER TABLE verkauf.kunden ALTER COLUMN vorname VARCHAR(50);
ALTER TABLE verkauf.bestellungen ALTER COLUMN bestelldatum DATETIME;
GO

-- @step ALTER: Spalte entfernen
ALTER TABLE verkauf.bestellungen DROP column bestellbetrag;
GO

-- @step DROP TABLE und neu erstellen
DROP TABLE verkauf.bestellungen;
GO
CREATE TABLE verkauf.bestellungen(
    bestellid INT IDENTITY(1,1),
    bestelldatum DATETIME,
    kundenid INT
);
GO

-- @step TRUNCATE TABLE
TRUNCATE TABLE verkauf.bestellungen;
GO

-- @step Schlüssel: Tabelle produkte mit Primärschlüssel
CREATE TABLE verkauf.produkte (
    produktid INT IDENTITY(1,1) PRIMARY KEY,
    produktname VARCHAR(100),
    preis MONEY,
    energielabel CHAR(1)
);
GO

-- @step Schlüssel: Primärschlüssel nachträglich
ALTER TABLE verkauf.kunden ADD PRIMARY KEY (kundenid);
ALTER TABLE verkauf.bestellungen ADD PRIMARY KEY (bestellid);
GO

-- @step Schlüssel: zusammengesetzter Schlüssel (Theorie-Beispiel, Tabelle existiert bereits)
-- @expect error
CREATE TABLE verkauf.kunden (
    kundenid INT IDENTITY(1,1),
    vorname varchar(30),
    nachname varchar(30)
    CONSTRAINT pk_kunden PRIMARY KEY (kundenid, nachname)
);
GO

-- @step Fremdschlüssel (benannt)
ALTER TABLE verkauf.bestellungen
ADD CONSTRAINT fk_bestellungen_kunden FOREIGN KEY (kundenid)
REFERENCES verkauf.kunden(kundenid);
GO

-- @step Benannten Constraint löschen und wieder erstellen
ALTER TABLE verkauf.bestellungen DROP CONSTRAINT fk_bestellungen_kunden;
ALTER TABLE verkauf.bestellungen
ADD CONSTRAINT fk_bestellungen_kunden FOREIGN KEY (kundenid)
REFERENCES verkauf.kunden(kundenid);
GO

-- @step Constraints: NOT NULL, DEFAULT, CHECK
ALTER TABLE verkauf.kunden ALTER COLUMN nachname VARCHAR(30) NOT NULL;
ALTER TABLE verkauf.kunden ADD DEFAULT 'unbekannt' FOR vorname;
ALTER TABLE verkauf.bestellungen ADD CHECK (bestelldatum > '20191231');
ALTER TABLE verkauf.produkte ADD CHECK (energielabel IN ('A','B','C','D','E'));
GO


-- =============================================================================
-- @exercise 02 Tag 1 · Aufgaben DDL
-- @source https://m106.ict-bz.ch/tag-1/ddl/aufgaben-ddl
-- @database m106
-- =============================================================================

-- @step CREATE 1: Tabelle bestellpositionen
-- @generated
CREATE TABLE verkauf.bestellpositionen (
    id INT IDENTITY(1,1) PRIMARY KEY,
    bestellid INT NOT NULL,
    produktid INT NOT NULL,
    menge INT NOT NULL
);
GO

-- @step CREATE 2: Schema intern
-- @generated
CREATE SCHEMA intern;
GO

-- @step CREATE 3: Tabelle mitarbeiter
-- @generated
CREATE TABLE intern.mitarbeiter (
    mitarbeiterid INT IDENTITY(1,1) PRIMARY KEY,
    vorname VARCHAR(50) NULL,
    nachname VARCHAR(50) NOT NULL,
    geschlecht CHAR(1) NOT NULL CHECK (geschlecht IN ('m', 'w', 'n')),
    geburtsdatum DATE NOT NULL,
    anstellungsdatum DATE NULL,
    kader BIT NULL
);
GO

-- @step CREATE 4: Tabelle lohnkonto
-- @generated
CREATE TABLE intern.lohnkonto (
    kontoid INT IDENTITY(1,1) PRIMARY KEY,
    iban VARCHAR(34) NOT NULL,
    mitarbeiterid INT NOT NULL FOREIGN KEY REFERENCES intern.mitarbeiter(mitarbeiterid),
    gueltigab DATE NOT NULL,
    gueltigbis DATE NULL
);
GO

-- @step ALTER 1: Spalte rabatt
-- @generated
ALTER TABLE verkauf.bestellpositionen ADD rabatt DECIMAL(5,2);
GO

-- @step ALTER 2: Unicode-Namen
-- @generated
ALTER TABLE intern.mitarbeiter ALTER COLUMN vorname NVARCHAR(50) NULL;
ALTER TABLE intern.mitarbeiter ALTER COLUMN nachname NVARCHAR(50) NOT NULL;
GO

-- @step ALTER 3: Spalte email
-- @generated
ALTER TABLE intern.mitarbeiter ADD email NVARCHAR(254) NULL;
GO

-- @step ALTER 4: Spalte kader entfernen
-- @generated
ALTER TABLE intern.mitarbeiter DROP COLUMN kader;
GO

-- @step Schlüssel 1: Fremdschlüssel bestellpositionen
-- @generated
ALTER TABLE verkauf.bestellpositionen
    ADD CONSTRAINT fk_bestellpositionen_bestellungen FOREIGN KEY (bestellid)
    REFERENCES verkauf.bestellungen(bestellid);
ALTER TABLE verkauf.bestellpositionen
    ADD CONSTRAINT fk_bestellpositionen_produkte FOREIGN KEY (produktid)
    REFERENCES verkauf.produkte(produktid);
GO

-- @step Schlüssel 2: Default für gueltigbis
-- @generated
-- The course asks for '31.12.9999'. That literal only works when the session
-- language uses dmy (German). The ISO format works with every language.
ALTER TABLE intern.lohnkonto ADD CONSTRAINT df_lohnkonto_gueltigbis DEFAULT '99991231' FOR gueltigbis;
GO

-- @step Kontrolle: Default greift beim Einfügen
-- @generated
INSERT INTO intern.mitarbeiter (vorname, nachname, geschlecht, geburtsdatum, email)
VALUES (N'Zoë', N'Müller', 'w', '20000115', N'zoe.mueller@example.com');
INSERT INTO intern.lohnkonto (iban, mitarbeiterid, gueltigab)
VALUES ('CH9300762011623852957', SCOPE_IDENTITY(), '20240101');
SELECT * FROM intern.lohnkonto;
GO


-- =============================================================================
-- @exercise 03 Tag 1 · DML Theorie (INSERT, UPDATE, DELETE, Cascading)
-- @source https://m106.ict-bz.ch/tag-1/operationen-dml
-- @database m106
-- =============================================================================

-- @step INSERT: einzelne Records
INSERT INTO verkauf.kunden (vorname, nachname) VALUES ('Hans', 'Meier');
INSERT INTO verkauf.kunden VALUES ('Peter', 'Müller');
INSERT INTO verkauf.kunden (nachname) VALUES ('Matter');
GO

-- @step INSERT: Fremdschlüsselverletzung
-- @expect error
INSERT INTO verkauf.bestellungen (bestelldatum, kundenid)
VALUES ('20230721 10:34:05', 10)
GO

-- @step INSERT: CHECK-Constraint verletzt
-- @expect error
INSERT INTO verkauf.produkte (produktname, energielabel) VALUES ('Elektrogrill', 'G');
GO

-- @step INSERT: mehrere Records
INSERT INTO verkauf.kunden (vorname, nachname)
VALUES ('Bruno', 'Moser'), ('Heinz', 'Manser');

INSERT INTO verkauf.produkte VALUES
('Zitronenpresse',4.9,'A'),
('Gartenlounge',224,NULL),
('Fahrradträger',334.5,NULL),
('Weinkühlschrank',139,'C');

INSERT INTO verkauf.bestellungen (bestelldatum, kundenid) VALUES
('20230910 11:20:07', 1),
('20231105 17:43:13', 2),
('20231227 09:32:55', 4);
GO

-- @step INSERT: aus SELECT einfügen
INSERT INTO verkauf.kunden
SELECT vorname, nachname FROM intern.mitarbeiter;
GO

-- @step UPDATE
UPDATE verkauf.kunden
SET vorname = 'Pete', nachname = 'Muller'
WHERE kundenid = 2;

UPDATE verkauf.kunden
SET nachname = 'Meyer'
WHERE nachname = 'Meier';
GO

-- @step DELETE: Produkt löschen
DELETE FROM verkauf.produkte WHERE produktid = 3;
GO

-- @step DELETE: referentielle Integrität verhindert Löschen
-- @expect error
DELETE FROM verkauf.kunden WHERE kundenid = 2;
GO

-- @step Cascading: ON UPDATE CASCADE
ALTER TABLE verkauf.bestellungen DROP CONSTRAINT fk_bestellungen_kunden;
ALTER TABLE verkauf.bestellungen
ADD CONSTRAINT fk_bestellungen_kunden FOREIGN KEY (kundenid)
REFERENCES verkauf.kunden(kundenid) ON UPDATE CASCADE;
GO

-- @step Cascading: ON DELETE CASCADE
ALTER TABLE verkauf.bestellungen DROP CONSTRAINT fk_bestellungen_kunden;
ALTER TABLE verkauf.bestellungen
ADD CONSTRAINT fk_bestellungen_kunden FOREIGN KEY (kundenid)
REFERENCES verkauf.kunden(kundenid) ON DELETE CASCADE;
GO

-- @step Cascading: Kunde 2 löschen und prüfen
DELETE FROM verkauf.kunden WHERE kundenid = 2;
SELECT * FROM verkauf.bestellungen WHERE kundenid = 2;
GO

-- @step Cascading: UPDATE und DELETE kombiniert
ALTER TABLE verkauf.bestellungen DROP CONSTRAINT fk_bestellungen_kunden;
ALTER TABLE verkauf.bestellungen
ADD CONSTRAINT fk_bestellungen_kunden FOREIGN KEY (kundenid)
REFERENCES verkauf.kunden(kundenid) ON UPDATE CASCADE ON DELETE CASCADE;
GO


-- =============================================================================
-- @exercise 04 Tag 1 · MERGE
-- @source https://m106.ict-bz.ch/tag-1/operationen-dml/merge
-- @database m106
-- =============================================================================

-- @step Tabellen erstellen und befüllen
CREATE TABLE produkte
(
   produktid INT PRIMARY KEY,
   produktname VARCHAR(100),
   preis MONEY
)
GO

INSERT INTO produkte
VALUES
   (1, 'Tee', 10.00),
   (2, 'Kaffee', 20.00),
   (3, 'Muffin', 30.00),
   (4, 'Kuchen', 40.00)
GO

CREATE TABLE updatedprodukte
(
   produktid INT PRIMARY KEY,
   produktname VARCHAR(100),
   preis MONEY
)
GO

INSERT INTO updatedprodukte
VALUES
   (1, 'Tee', 10.00),
   (2, 'Kaffee', 25.00),
   (3, 'Muffin', 35.00),
   (5, 'Pizza', 60.00)
GO

-- @step Tabellen abfragen
SELECT * FROM produkte;
SELECT * FROM updatedprodukte;
GO

-- @step MERGE ausführen
MERGE produkte AS TARGET
USING updatedprodukte AS SOURCE
ON (TARGET.produktid = SOURCE.produktid)
WHEN MATCHED AND TARGET.produktname <> SOURCE.produktname OR TARGET.preis <> SOURCE.preis
THEN UPDATE SET TARGET.produktname = SOURCE.produktname, TARGET.preis = SOURCE.preis
WHEN NOT MATCHED BY TARGET
THEN INSERT (produktid, produktname, preis) VALUES (SOURCE.produktid, SOURCE.produktname, SOURCE.preis)
WHEN NOT MATCHED BY SOURCE
THEN DELETE;
GO

-- @step Resultat prüfen
SELECT * FROM produkte;
GO


-- =============================================================================
-- @exercise 05 Tag 1 · Aufgaben DML
-- @source https://m106.ict-bz.ch/tag-1/operationen-dml/aufgaben-dml
-- @database m106
-- =============================================================================

-- @step INSERT 1: Kundin Barbara Traufer
-- @generated
INSERT INTO verkauf.kunden (vorname, nachname) VALUES ('Barbara', 'Traufer');
GO

-- @step INSERT 2: drei Produkte
-- @generated
INSERT INTO verkauf.produkte (produktname, preis, energielabel) VALUES
('Toaster', 39.90, 'B'),
('Kaffeemaschine', 249.00, 'A'),
('Mixer', 89.50, 'C');
GO

-- @step INSERT 3: zwei Bestellungen für Barbara Traufer
-- @generated
INSERT INTO verkauf.bestellungen (bestelldatum, kundenid)
SELECT '20240115 10:00:00', kundenid FROM verkauf.kunden WHERE vorname = 'Barbara' AND nachname = 'Traufer'
UNION ALL
SELECT '20240220 14:30:00', kundenid FROM verkauf.kunden WHERE vorname = 'Barbara' AND nachname = 'Traufer';
GO

-- @step UPDATE 1: Vorname von Kundin 3
-- @generated
UPDATE verkauf.kunden SET vorname = 'Maria' WHERE kundenid = 3;
GO

-- @step UPDATE 2: Produkt 2 umbenennen und Preis erhöhen
-- @generated
UPDATE verkauf.produkte SET produktname = 'Zitruspresse', preis = preis + 10 WHERE produktid = 2;
GO

-- @step DELETE 1: Bestellungen von Bruno Moser
-- @generated
DELETE FROM verkauf.bestellungen
WHERE kundenid = (SELECT kundenid FROM verkauf.kunden WHERE vorname = 'Bruno' AND nachname = 'Moser');
GO

-- @step DELETE 2: Überlegung (Fremdschlüssel prüfen statt löschen)
-- @generated
SELECT fk.name, OBJECT_NAME(fk.parent_object_id) AS tabelle, fk.delete_referential_action_desc
FROM sys.foreign_keys fk
WHERE fk.referenced_object_id = OBJECT_ID('verkauf.kunden');
GO


-- =============================================================================
-- @exercise 06 Tag 2 · Transaktionen: Geld überweisen (Musterbank)
-- @source https://m106.ict-bz.ch/tag-2/transaktionen/beispiel-geld-uberweisen
-- =============================================================================

-- @step Testvorbereitung: Musterbank entfernen
USE master;
IF DB_ID('Musterbank') IS NOT NULL
BEGIN
    ALTER DATABASE Musterbank SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE Musterbank;
END
GO

-- @step Datenbank und Konten erstellen
CREATE DATABASE Musterbank;
GO
USE Musterbank;
CREATE TABLE Accounts (
	AccountID INT IDENTITY(1,1) NOT NULL,
	CustomerName NVARCHAR(200) NOT NULL,
	Currency NCHAR(20) NOT NULL DEFAULT 'CHF',
	AccountBalance MONEY NOT NULL DEFAULT 0,
    PRIMARY KEY (AccountID)
);
GO
INSERT INTO Accounts (CustomerName, AccountBalance) VALUES
('Max Mustermann', 1200),
('Jane Doe', 1500);
GO

-- @step Überweisung ohne Transaktion
USE Musterbank;
UPDATE Accounts SET AccountBalance = AccountBalance - 500 WHERE AccountID = 1;
UPDATE Accounts SET AccountBalance = AccountBalance + 500 WHERE AccountID = 2;
GO

-- @step Transaktion mit COMMIT
BEGIN TRANSACTION;
UPDATE Accounts SET AccountBalance = AccountBalance - 500 WHERE AccountID = 1;
UPDATE Accounts SET AccountBalance = AccountBalance + 500 WHERE AccountID = 2;
COMMIT TRANSACTION;
GO

-- @step Transaktion mit ROLLBACK
BEGIN TRANSACTION;
UPDATE Accounts SET AccountBalance = AccountBalance - 500 WHERE AccountID = 1;
UPDATE Accounts SET AccountBalance = AccountBalance + 500 WHERE AccountID = 2;
ROLLBACK TRANSACTION;
SELECT * FROM Accounts;
GO

-- @step Constraint gegen Kontoüberziehung
ALTER TABLE Accounts
ADD CONSTRAINT CHK_Accounts_Kontoueberziehung CHECK (AccountBalance >= 0);
GO

-- @step 5000 überweisen: Lastschrift verletzt den Constraint
-- @expect error
UPDATE Accounts SET AccountBalance = AccountBalance - 5000 WHERE AccountID = 1;
GO

-- @step 5000 überweisen: Gutschrift wird trotzdem gebucht
UPDATE Accounts SET AccountBalance = AccountBalance + 5000 WHERE AccountID = 2;
SELECT * FROM Accounts;
GO

-- @step TRY .. CATCH mit Transaktion (mehrmals ausführen)
BEGIN TRANSACTION

BEGIN TRY
    UPDATE Accounts SET AccountBalance = AccountBalance - 500 WHERE AccountID = 1
    UPDATE Accounts SET AccountBalance = AccountBalance + 500 WHERE AccountID = 2
    COMMIT TRANSACTION
    SELECT 'COMMITED: Transaktion von CHF 500 war erfolgreich!' AS Meldung
END TRY

BEGIN CATCH
    ROLLBACK TRANSACTION
    SELECT 'ROLLBACK: Zu wenig Geld auf dem Konto!' AS Meldung
END CATCH

GO
SELECT * FROM Accounts;
GO

-- @step Zusatz: Tabelle Postings
CREATE TABLE Postings (
    PostingID INT IDENTITY(1,1) NOT NULL,
    AccountID_FK INT NOT NULL,
    Amount MONEY NOT NULL,
    Currency NCHAR(20) NOT NULL DEFAULT 'CHF',
    ExecutionDate DATETIME NOT NULL,
    Notes NVARCHAR(200),
    PRIMARY KEY (PostingID),
    FOREIGN KEY (AccountID_FK) REFERENCES Accounts(AccountID)
)
GO

-- @step Zusatz: Transaktion mit Buchungen und Variablen
-- @generated
DECLARE @Amount INT;
SET @Amount = 500;
DECLARE @AccountIDSender INT;
SET @AccountIDSender = 2;
DECLARE @AccountIDRecipient INT;
SET @AccountIDRecipient = 1;

BEGIN TRY
    BEGIN TRANSACTION;
        UPDATE Accounts SET AccountBalance = AccountBalance - @Amount WHERE AccountID = @AccountIDSender;
        INSERT INTO Postings (AccountID_FK, Amount, ExecutionDate, Notes)
               VALUES (@AccountIDSender, -@Amount, GETDATE(),
                       CONCAT('Lastschrift: Überweisung an Konto ', @AccountIDRecipient));
        UPDATE Accounts SET AccountBalance = AccountBalance + @Amount WHERE AccountID = @AccountIDRecipient;
        INSERT INTO Postings (AccountID_FK, Amount, ExecutionDate, Notes)
               VALUES (@AccountIDRecipient, +@Amount, GETDATE(),
                       CONCAT('Gutschrift: Überweisung von Konto ', @AccountIDSender));
    COMMIT TRANSACTION;
    SELECT 'COMMITTED' AS Meldung;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    SELECT 'ROLLBACK: ' + ERROR_MESSAGE() AS Meldung;
END CATCH
GO
SELECT * FROM Accounts;
SELECT * FROM Postings;
GO


-- =============================================================================
-- @exercise 07 Tag 2 · Aufgaben Transaktionen (WWI)
-- @source https://m106.ict-bz.ch/tag-2/transaktionen/aufgaben-transaktionen
-- @database WideWorldImporters
-- =============================================================================

-- @step Testvorbereitung: Testbestellungen früherer Durchläufe entfernen
-- @generated
IF OBJECT_ID('Warehouse.CK_StockItemHoldings_QuantityOnHand', 'C') IS NOT NULL
    ALTER TABLE Warehouse.StockItemHoldings DROP CONSTRAINT CK_StockItemHoldings_QuantityOnHand;
UPDATE h SET h.QuantityOnHand = h.QuantityOnHand + ol.PickedQuantity
FROM Warehouse.StockItemHoldings h
JOIN Sales.OrderLines ol ON ol.StockItemID = h.StockItemID
JOIN Sales.Orders o ON o.OrderID = ol.OrderID
WHERE o.InternalComments = N'm106-loadtest';
DELETE ol FROM Sales.OrderLines ol
JOIN Sales.Orders o ON o.OrderID = ol.OrderID
WHERE o.InternalComments = N'm106-loadtest';
DELETE FROM Sales.Orders WHERE InternalComments = N'm106-loadtest';
GO

-- @step Tabellen kontrollieren (vorher)
SELECT TOP (5) * FROM Sales.Orders  ORDER BY OrderID DESC;
SELECT TOP (10) * FROM Sales.OrderLines ORDER BY OrderLineID DESC;
GO

-- @step 1. Bestellung erfassen, mit ROLLBACK
-- @generated
DECLARE @CustomerID INT, @ContactPersonID INT, @SalespersonID INT, @NewOrderID INT;
DECLARE @NewOrders TABLE (OrderID INT);

SELECT @CustomerID = CustomerID, @ContactPersonID = PrimaryContactPersonID
FROM Sales.Customers WHERE CustomerName = 'Nils Kaulins';
SELECT TOP (1) @SalespersonID = PersonID FROM Application.People WHERE IsSalesperson = 1 ORDER BY PersonID;

BEGIN TRANSACTION;
INSERT INTO Sales.Orders (CustomerID, SalespersonPersonID, ContactPersonID, OrderDate,
                          ExpectedDeliveryDate, CustomerPurchaseOrderNumber,
                          IsUndersupplyBackordered, InternalComments, LastEditedBy)
OUTPUT INSERTED.OrderID INTO @NewOrders
VALUES (@CustomerID, @SalespersonID, @ContactPersonID, CAST(GETDATE() AS date),
        DATEADD(day, 3, CAST(GETDATE() AS date)), CAST(10000 + ABS(CHECKSUM(NEWID())) % 90000 AS nvarchar(20)),
        1, N'm106-loadtest', @SalespersonID);
SELECT @NewOrderID = OrderID FROM @NewOrders;

INSERT INTO Sales.OrderLines (OrderID, StockItemID, Description, PackageTypeID, Quantity,
                              UnitPrice, TaxRate, PickedQuantity, LastEditedBy)
SELECT @NewOrderID, ol.StockItemID, ol.Description, ol.PackageTypeID, v.Quantity,
       ol.UnitPrice, ol.TaxRate, 0, @SalespersonID
FROM (VALUES ('USB food flash drive - hot dog', 20), ('USB food flash drive - banana', 10)) AS v(Description, Quantity)
CROSS APPLY (SELECT TOP (1) * FROM Sales.OrderLines x WHERE x.Description = v.Description ORDER BY x.OrderLineID) AS ol;
ROLLBACK TRANSACTION;
GO

-- @step 1. Bestellung erfassen, mit COMMIT
-- @generated
DECLARE @CustomerID INT, @ContactPersonID INT, @SalespersonID INT, @NewOrderID INT;
DECLARE @NewOrders TABLE (OrderID INT);

SELECT @CustomerID = CustomerID, @ContactPersonID = PrimaryContactPersonID
FROM Sales.Customers WHERE CustomerName = 'Nils Kaulins';
SELECT TOP (1) @SalespersonID = PersonID FROM Application.People WHERE IsSalesperson = 1 ORDER BY PersonID;

BEGIN TRANSACTION;
INSERT INTO Sales.Orders (CustomerID, SalespersonPersonID, ContactPersonID, OrderDate,
                          ExpectedDeliveryDate, CustomerPurchaseOrderNumber,
                          IsUndersupplyBackordered, InternalComments, LastEditedBy)
OUTPUT INSERTED.OrderID INTO @NewOrders
VALUES (@CustomerID, @SalespersonID, @ContactPersonID, CAST(GETDATE() AS date),
        DATEADD(day, 3, CAST(GETDATE() AS date)), CAST(10000 + ABS(CHECKSUM(NEWID())) % 90000 AS nvarchar(20)),
        1, N'm106-loadtest', @SalespersonID);
SELECT @NewOrderID = OrderID FROM @NewOrders;

INSERT INTO Sales.OrderLines (OrderID, StockItemID, Description, PackageTypeID, Quantity,
                              UnitPrice, TaxRate, PickedQuantity, LastEditedBy)
SELECT @NewOrderID, ol.StockItemID, ol.Description, ol.PackageTypeID, v.Quantity,
       ol.UnitPrice, ol.TaxRate, 0, @SalespersonID
FROM (VALUES ('USB food flash drive - hot dog', 20), ('USB food flash drive - banana', 10)) AS v(Description, Quantity)
CROSS APPLY (SELECT TOP (1) * FROM Sales.OrderLines x WHERE x.Description = v.Description ORDER BY x.OrderLineID) AS ol;
COMMIT TRANSACTION;
GO

-- @step Tabellen kontrollieren (nachher)
SELECT TOP (5) * FROM Sales.Orders  ORDER BY OrderID DESC;
SELECT TOP (10) * FROM Sales.OrderLines ORDER BY OrderLineID DESC;
GO

-- @step Lagerbestand kontrollieren (vorher)
SELECT StockItemID, QuantityOnHand, LastEditedWhen
FROM Warehouse.StockItemHoldings
WHERE StockItemID IN (6, 9);
GO

-- @step 2. Ausliefern, abholen und Lagerbestand reduzieren
-- @generated
DECLARE @CustomerID INT = (SELECT CustomerID FROM Sales.Customers WHERE CustomerName = 'Nils Kaulins');
DECLARE @OrderID INT = (SELECT TOP (1) OrderID FROM Sales.Orders WHERE CustomerID = @CustomerID ORDER BY OrderID DESC);

BEGIN TRANSACTION;
UPDATE Sales.OrderLines
SET PickedQuantity = Quantity, PickingCompletedWhen = SYSDATETIME(), LastEditedWhen = SYSDATETIME()
WHERE OrderID = @OrderID;

UPDATE Sales.Orders
SET PickedByPersonID = ContactPersonID, PickingCompletedWhen = SYSDATETIME(), LastEditedWhen = SYSDATETIME()
WHERE OrderID = @OrderID;

UPDATE h
SET h.QuantityOnHand = h.QuantityOnHand - ol.Quantity,
    h.LastEditedBy = o.LastEditedBy,
    h.LastEditedWhen = SYSDATETIME()
FROM Warehouse.StockItemHoldings h
JOIN Sales.OrderLines ol ON ol.StockItemID = h.StockItemID
JOIN Sales.Orders o ON o.OrderID = ol.OrderID
WHERE ol.OrderID = @OrderID;
COMMIT TRANSACTION;
GO

-- @step Lagerbestand kontrollieren (nachher)
SELECT StockItemID, QuantityOnHand, LastEditedWhen
FROM Warehouse.StockItemHoldings
WHERE StockItemID IN (6, 9);
GO

-- @step 3. Constraint: Lagerbestand nie negativ
-- @generated
ALTER TABLE Warehouse.StockItemHoldings
ADD CONSTRAINT CK_StockItemHoldings_QuantityOnHand CHECK (QuantityOnHand >= 0);
GO

-- @step 3. TRY-CATCH: zu grosse Auslieferung wird zurückgerollt
-- @generated
DECLARE @CustomerID INT = (SELECT CustomerID FROM Sales.Customers WHERE CustomerName = 'Nils Kaulins');
DECLARE @OrderID INT = (SELECT TOP (1) OrderID FROM Sales.Orders WHERE CustomerID = @CustomerID ORDER BY OrderID DESC);

BEGIN TRY
    BEGIN TRANSACTION;
    UPDATE h
    SET h.QuantityOnHand = h.QuantityOnHand - 100000000, h.LastEditedWhen = SYSDATETIME()
    FROM Warehouse.StockItemHoldings h
    JOIN Sales.OrderLines ol ON ol.StockItemID = h.StockItemID
    WHERE ol.OrderID = @OrderID;
    COMMIT TRANSACTION;
    SELECT 'COMMIT (unerwartet)' AS Meldung;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    SELECT 'ROLLBACK: ' + ERROR_MESSAGE() AS Meldung;
END CATCH
GO

-- @step Aufräumen: Testbestellung und Constraint entfernen
-- @generated
IF OBJECT_ID('Warehouse.CK_StockItemHoldings_QuantityOnHand', 'C') IS NOT NULL
    ALTER TABLE Warehouse.StockItemHoldings DROP CONSTRAINT CK_StockItemHoldings_QuantityOnHand;
UPDATE h SET h.QuantityOnHand = h.QuantityOnHand + ol.PickedQuantity
FROM Warehouse.StockItemHoldings h
JOIN Sales.OrderLines ol ON ol.StockItemID = h.StockItemID
JOIN Sales.Orders o ON o.OrderID = ol.OrderID
WHERE o.InternalComments = N'm106-loadtest';
DELETE ol FROM Sales.OrderLines ol
JOIN Sales.Orders o ON o.OrderID = ol.OrderID
WHERE o.InternalComments = N'm106-loadtest';
DELETE FROM Sales.Orders WHERE InternalComments = N'm106-loadtest';
GO


-- =============================================================================
-- @exercise 08 Tag 2 · DQL Theorie: SELECT, WHERE, CASE
-- @source https://m106.ict-bz.ch/tag-2/operationen-dql/select
-- @database WideWorldImporters
-- =============================================================================

-- @step SELECT: berechneter Wert und TOP
SELECT CustomerID, CustomerID * 10 as [Neue Kundennummer]
FROM Sales.Customers;
SELECT TOP 10 * FROM Sales.Customers;
GO

-- @step SELECT Aufgabe 1: Kunden
SELECT * FROM Sales.Customers;
SELECT CustomerName, DeliveryAddressLine1 FROM Sales.Customers;
GO

-- @step SELECT Aufgabe 2: Alias
SELECT CustomerName, PhoneNumber as 'Telefonnummer'
FROM Sales.Customers;
GO

-- @step SELECT Aufgabe 3: Länder mit ISO-Code
SELECT CountryName + ' (' + IsoAlpha3Code + ')' AS 'Land'
FROM Application.Countries ORDER BY CountryName DESC;
GO

-- @step SELECT Aufgabe 4: DISTINCT
SELECT DISTINCT Continent FROM Application.Countries;
GO

-- @step SELECT Aufgabe 5: die 3 ältesten Bestellungen
SELECT TOP 3 * FROM Sales.Orders ORDER BY OrderDate ASC;
GO

-- @step WHERE Aufgabe 1: Switzerland
SELECT CountryID, FormalName, SubRegion FROM Application.Countries
WHERE CountryName = 'Switzerland';
GO

-- @step WHERE Aufgabe 2: Namen nicht mit a
SELECT * FROM Application.People
WHERE FullName LIKE '[^a]%';

SELECT * FROM Application.People
WHERE FullName NOT LIKE 'a%';
GO

-- @step WHERE Aufgabe 3: Bestellungen Januar 2016
SELECT * FROM Sales.Orders
WHERE OrderDate BETWEEN '2016-01-01' and '2016-01-31'
ORDER BY OrderDate DESC
GO

-- @step CASE: QuantityText
SELECT OrderID, Quantity,
CASE
    WHEN Quantity > 10 THEN 'Die Bestellmenge ist groesser als 10'
    WHEN Quantity = 10 THEN 'Die Bestellmenge ist 10'
    ELSE 'Die Bestellmenge ist kleiner als 10'
END AS QuantityText
FROM Sales.OrderLines;
GO


-- =============================================================================
-- @exercise 09 Tag 2 · DQL Theorie: JOIN, Gruppierungen, Unterabfragen, Mengen
-- @source https://m106.ict-bz.ch/tag-2/operationen-dql/join
-- @database WideWorldImporters
-- =============================================================================

-- @step JOIN Aufgabe 1: Tucson
SELECT c.CityName, sp.StateProvinceName
FROM Application.Cities c
INNER JOIN Application.StateProvinces sp on sp.StateProvinceID = c.StateProvinceID
WHERE c.CityName = 'Tucson'
GO

-- @step JOIN Aufgabe 2a: Supermärkte
SELECT c.CustomerName, cc.CustomerCategoryName
FROM Sales.Customers c
INNER JOIN Sales.CustomerCategories cc ON cc.CustomerCategoryID = c.CustomerCategoryID
WHERE CustomerCategoryName = 'Supermarket'
GO

-- @step JOIN Aufgabe 2b: leere Kundenkategorien
SELECT c.CustomerName, cc.CustomerCategoryName
FROM Sales.Customers c
RIGHT JOIN Sales.CustomerCategories cc ON cc.CustomerCategoryID = c.CustomerCategoryID
WHERE c.CustomerName is null

SELECT c.CustomerID, c.CustomerName, cc.CustomerCategoryName
FROM Sales.CustomerCategories cc
LEFT JOIN   Sales.Customers c ON cc.CustomerCategoryID = c.CustomerCategoryID
WHERE c.CustomerName is null
GO

-- @step JOIN Aufgabe 3: Produktgruppen
SELECT si.StockItemID, si.StockItemName, sg.StockGroupName
FROM Warehouse.StockItems si
INNER JOIN Warehouse.StockItemStockGroups sisg ON sisg.StockItemID = si.StockItemID
INNER JOIN Warehouse.StockGroups sg ON sg.StockGroupID = sisg.StockGroupID
ORDER BY si.StockItemID ASC
GO

-- @step Gruppierungen Aufgabe 1: Preise
SELECT AVG(UnitPrice) Durchschnitt,
       MIN(UnitPrice) Minimum,
       MAX(UnitPrice) Maximum
FROM Warehouse.StockItems;
GO

-- @step Gruppierungen Aufgabe 2: Gesamtumsatz
SELECT SUM(Quantity * UnitPrice)
FROM Sales.OrderLines
GO

-- @step Gruppierungen Aufgabe 3: Tage mit 100+ Rechnungen
SELECT InvoiceDate, COUNT(*) AS 'Anzahl Rechnungen'
FROM sales.Invoices
GROUP BY InvoiceDate
HAVING COUNT(*) >= 100
ORDER BY COUNT(*) DESC
GO

-- @step Unterabfragen Aufgabe 1: überdurchschnittlich teure Produkte
SELECT StockItemID, StockItemName, UnitPrice
FROM Warehouse.StockItems
WHERE UnitPrice > (SELECT AVG(UnitPrice)
                   FROM Warehouse.StockItems);
GO

-- @step Unterabfragen Aufgabe 2: mehr als 4 Bestellungen pro Tag
SELECT c.CustomerID, c.CustomerName, o.OrderDate, o.AnzahlBestellungen
FROM Sales.Customers c
JOIN (SELECT CustomerID, OrderDate, COUNT(*) AS AnzahlBestellungen
        FROM Sales.Orders
        GROUP BY CustomerID, OrderDate
        HAVING COUNT(*) > 4) AS o
ON c.CustomerID = o.CustomerID

SELECT C.CustomerID, CustomerName, O.OrderDate, COUNT(O.OrderID) AS AnzahlBestellungen
  FROM Sales.Customers AS C
  JOIN Sales.Orders AS O ON C.CustomerID = O.CustomerID
  GROUP BY C.CustomerID, CustomerName, O.OrderDate
  HAVING COUNT(O.OrderID) > 4
GO

-- @step Unterabfragen Aufgabe 3: mehr als 50'000 mal bestellt
SELECT * FROM Warehouse.StockItems AS s
WHERE (
    SELECT SUM(Quantity)
    FROM Sales.OrderLines AS o
    WHERE o.StockItemID = s.StockItemID
) > 50000;

SELECT * FROM Warehouse.StockItems
WHERE StockItemID IN (
    SELECT StockItemID
    FROM Sales.OrderLines
    GROUP BY StockItemID
    HAVING SUM(Quantity) > 50000
)
GO

-- @step Mengen Aufgabe 1: INTERSECT und EXCEPT
SELECT FullName FROM Application.People
INTERSECT
SELECT CustomerName FROM Sales.Customers

SELECT CustomerName FROM Sales.Customers
EXCEPT
SELECT FullName FROM Application.People
GO

-- @step Mengen Aufgabe 2: Fotos von Personen und Produkten
SELECT FullName, Photo FROM Application.People
UNION
SELECT StockItemName, Photo FROM Warehouse.StockItems;
GO


-- =============================================================================
-- @exercise 10 Tag 2 · Aufgaben DQL
-- @source https://m106.ict-bz.ch/tag-2/operationen-dql/aufgaben-dql
-- @database WideWorldImporters
-- =============================================================================

-- @step SELECT 1: aktive Kunden
-- @generated
SELECT * FROM Sales.Customers WHERE IsOnCreditHold = 0;
GO

-- @step SELECT 2: Vor- und Nachnamen der Benutzer
-- @generated
SELECT PreferredName AS Vorname,
       LTRIM(SUBSTRING(FullName, CHARINDEX(' ', FullName + ' '), 200)) AS Nachname
FROM Application.People
WHERE IsPermittedToLogon = 1;
GO

-- @step SELECT 3: Liefermethoden
-- @generated
SELECT DeliveryMethodID, DeliveryMethodName FROM Application.DeliveryMethods;
GO

-- @step SELECT 4: Adresse konkateniert
-- @generated
SELECT CustomerID, CustomerName,
       CONCAT_WS(', ', PostalAddressLine1, PostalAddressLine2, PostalPostalCode) AS Address
FROM Sales.Customers;
GO

-- @step WHERE 1+2: Anzahl Mitarbeiter und Verkäufer
-- @generated
SELECT COUNT(*) AS Mitarbeiter FROM Application.People WHERE IsEmployee = 1;
SELECT COUNT(*) AS Verkaeufer FROM Application.People WHERE IsSalesperson = 1;
GO

-- @step WHERE 3+4: Städte
-- @generated
SELECT CityID, CityName, LatestRecordedPopulation FROM Application.Cities WHERE LatestRecordedPopulation > 10000;
SELECT CityID, CityName FROM Application.Cities WHERE CityName LIKE 'Ab%';
GO

-- @step JOIN 1: Kunden mit Bestellungen
-- @generated
SELECT c.CustomerID, c.CustomerName, o.OrderID
FROM Sales.Customers c
INNER JOIN Sales.Orders o ON o.CustomerID = c.CustomerID;
GO

-- @step JOIN 2: Kunden ohne Bestellungen
-- @generated
SELECT c.CustomerID, c.CustomerName
FROM Sales.Customers c
LEFT JOIN Sales.Orders o ON o.CustomerID = c.CustomerID
WHERE o.OrderID IS NULL;
GO

-- @step JOIN 3: Rechnungsadresse
-- @generated
SELECT c.CustomerID, c.CustomerName, b.CustomerName AS Rechnungsempfaenger,
       b.PostalAddressLine1, b.PostalAddressLine2, b.PostalPostalCode
FROM Sales.Customers c
JOIN Sales.Customers b ON b.CustomerID = c.BillToCustomerID;
GO

-- @step CASE: Rollen
-- @generated
SELECT FullName AS [Vollständiger Name], PhoneNumber AS [Telefon-Nummer], FaxNumber AS [Fax-Nummer],
       CASE
           WHEN IsSalesperson = 1 THEN 'Verkäufer'
           WHEN IsEmployee = 1 THEN 'Mitarbeiter'
           ELSE 'Kunde'
       END AS Rolle
FROM Application.People
WHERE PhoneNumber IS NOT NULL AND FaxNumber IS NOT NULL;
GO

-- @step Gruppierungen 1+2: zehn teuerste Bestellungen und deren Kunden
-- @generated
SELECT TOP 10 OrderID, SUM(Quantity * UnitPrice) AS Bestellwert
FROM Sales.OrderLines
GROUP BY OrderID
ORDER BY Bestellwert DESC;

SELECT TOP 10 o.OrderID, c.CustomerName, SUM(ol.Quantity * ol.UnitPrice) AS Bestellwert
FROM Sales.Orders o
JOIN Sales.OrderLines ol ON ol.OrderID = o.OrderID
JOIN Sales.Customers c ON c.CustomerID = o.CustomerID
GROUP BY o.OrderID, c.CustomerName
ORDER BY Bestellwert DESC;
GO

-- @step Gruppierungen 3: zehn umsatzstärkste Kunden
-- @generated
SELECT TOP 10 c.CustomerID, c.CustomerName, SUM(ol.Quantity * ol.UnitPrice) AS Umsatz
FROM Sales.Customers c
JOIN Sales.Orders o ON o.CustomerID = c.CustomerID
JOIN Sales.OrderLines ol ON ol.OrderID = o.OrderID
GROUP BY c.CustomerID, c.CustomerName
ORDER BY Umsatz DESC;
GO

-- @step Gruppierungen 4: Provinzen pro Land
-- @generated
SELECT co.CountryName, COUNT(*) AS AnzahlProvinzen
FROM Application.StateProvinces sp
JOIN Application.Countries co ON co.CountryID = sp.CountryID
GROUP BY co.CountryName;
GO

-- @step Gruppierungen 5: Bestellungen mit 5+ Positionen
-- @generated
SELECT OrderID, COUNT(*) AS Positionen
FROM Sales.OrderLines
GROUP BY OrderID
HAVING COUNT(*) >= 5;
GO

-- @step Unterabfragen: Kundenkategorien über die gesamte Laufbahn
-- @generated
SELECT DISTINCT CustomerCategoryName
FROM (SELECT CustomerCategoryName FROM Sales.CustomerCategories FOR SYSTEM_TIME ALL) AS alle;
GO

-- @step Spezial 1: Übersicht 2013
-- @generated
SELECT
    (SELECT COUNT(*) FROM Sales.Customers) AS AnzahlKunden,
    (SELECT COUNT(*) FROM Sales.Orders WHERE OrderDate BETWEEN '2013-01-01' AND '2013-12-31') AS Bestellungen2013,
    SUM(CASE WHEN o.OrderDate BETWEEN '2013-01-01' AND '2013-03-31' THEN ol.Quantity * ol.UnitPrice END) AS [Jan-Mär 2013],
    SUM(CASE WHEN o.OrderDate BETWEEN '2013-04-01' AND '2013-06-30' THEN ol.Quantity * ol.UnitPrice END) AS [Apr-Jun 2013],
    SUM(CASE WHEN o.OrderDate BETWEEN '2013-07-01' AND '2013-09-30' THEN ol.Quantity * ol.UnitPrice END) AS [Jul-Sep 2013],
    SUM(CASE WHEN o.OrderDate BETWEEN '2013-10-01' AND '2013-12-31' THEN ol.Quantity * ol.UnitPrice END) AS [Okt-Dez 2013]
FROM Sales.Orders o
JOIN Sales.OrderLines ol ON ol.OrderID = o.OrderID;
GO

-- @step Spezial 2: Bestellvolumen 2013-2016 pro Jahr
-- @generated
SELECT
    SUM(CASE WHEN YEAR(o.OrderDate) = 2013 THEN ol.Quantity * ol.UnitPrice END) AS [2013],
    SUM(CASE WHEN YEAR(o.OrderDate) = 2014 THEN ol.Quantity * ol.UnitPrice END) AS [2014],
    SUM(CASE WHEN YEAR(o.OrderDate) = 2015 THEN ol.Quantity * ol.UnitPrice END) AS [2015],
    SUM(CASE WHEN YEAR(o.OrderDate) = 2016 THEN ol.Quantity * ol.UnitPrice END) AS [2016]
FROM Sales.Orders o
JOIN Sales.OrderLines ol ON ol.OrderID = o.OrderID;
GO


-- =============================================================================
-- @exercise 11 Tag 3 · Views
-- @source https://m106.ict-bz.ch/tag-3/views
-- @database WideWorldImporters
-- =============================================================================

-- @step Testvorbereitung: Views früherer Durchläufe entfernen
DROP VIEW IF EXISTS CalifornianCities;
DROP VIEW IF EXISTS v_Lagerverwaltung;
GO

-- @step View CalifornianCities erstellen
CREATE VIEW CalifornianCities AS
    SELECT c.CityID, c.CityName, sp.StateProvinceID, sp.StateProvinceCode,  sp.StateProvinceName
    FROM Application.Cities c
    INNER JOIN Application.StateProvinces sp on c.StateProvinceID = sp.StateProvinceID
    WHERE StateProvinceName = 'California'
WITH CHECK OPTION;
GO

-- @step Los Angeles abfragen
SELECT * FROM CalifornianCities WHERE CityName = 'Los Angeles';
GO

-- @step View löschen
DROP VIEW CalifornianCities;
GO

-- @step Gruppenaufgabe: View für eine Rolle (Lagerverwaltung)
-- @generated
CREATE VIEW v_Lagerverwaltung AS
    SELECT si.StockItemID, si.StockItemName, h.QuantityOnHand, h.BinLocation, h.ReorderLevel
    FROM Warehouse.StockItems si
    JOIN Warehouse.StockItemHoldings h ON h.StockItemID = si.StockItemID;
GO
SELECT * FROM v_Lagerverwaltung WHERE QuantityOnHand < ReorderLevel;
GO
DROP VIEW v_Lagerverwaltung;
GO


-- =============================================================================
-- @exercise 12 Tag 3 · Authentifizierung und Autorisierung (Aufgaben)
-- @source https://m106.ict-bz.ch/tag-3/datensicherheit/autorisierung-1
-- @database WideWorldImporters
-- =============================================================================

-- @step Testvorbereitung: Logins früherer Durchläufe entfernen
DROP TABLE IF EXISTS Warehouse.lt_stella_test;
DROP USER IF EXISTS ethan;
DROP USER IF EXISTS stella;
IF SUSER_ID('ethan') IS NOT NULL DROP LOGIN ethan;
IF SUSER_ID('stella') IS NOT NULL DROP LOGIN stella;
GO

-- @step 1. Login ethan
-- @generated
USE master;
CREATE LOGIN ethan WITH PASSWORD = 'WWI4eth!';
GO

-- @step 2. User ethan mit Leserechten
-- @generated
USE WideWorldImporters;
CREATE USER ethan FOR LOGIN ethan;
ALTER ROLE db_datareader ADD MEMBER ethan;
GO

-- @step 3. ethan darf Orders und OrderLines ändern
-- @generated
GRANT UPDATE ON Sales.Orders TO ethan;
GRANT UPDATE ON Sales.OrderLines TO ethan;
GO

-- @step 4. ethan darf Invoices und InvoiceLines nicht mutieren
-- @generated
DENY INSERT, UPDATE, DELETE ON Sales.Invoices TO ethan;
DENY INSERT, UPDATE, DELETE ON Sales.InvoiceLines TO ethan;
GO

-- @step Test: ethan liest und ändert Orders
-- @generated
EXECUTE AS USER = 'ethan';
SELECT TOP 5 OrderID, CustomerID, OrderDate FROM Sales.Orders;
UPDATE Sales.Orders SET Comments = Comments WHERE OrderID = 1;
REVERT;
GO

-- @step Test: ethan darf keine Rechnungen löschen
-- @generated
-- @expect error
EXECUTE AS USER = 'ethan';
DELETE FROM Sales.Invoices WHERE InvoiceID = -1;
REVERT;
GO

-- @step Test: ethan darf keine Bestellungen einfügen
-- @generated
-- @expect error
EXECUTE AS USER = 'ethan';
INSERT INTO Sales.Orders (CustomerID) VALUES (1);
REVERT;
GO

-- @step 5. Login und User stella
-- @generated
USE master;
CREATE LOGIN stella WITH PASSWORD = 'WWI4ste!', CHECK_EXPIRATION = OFF, CHECK_POLICY = ON;
ALTER SERVER ROLE bulkadmin ADD MEMBER stella;
USE WideWorldImporters;
CREATE USER stella FOR LOGIN stella;
GRANT INSERT ON SCHEMA::Warehouse TO stella;
GO

-- @step 6. stella darf Tabellen im Schema Warehouse erstellen
-- @generated
GRANT CREATE TABLE TO stella;
GRANT ALTER ON SCHEMA::Warehouse TO stella;
GO

-- @step Test: stella erstellt eine Tabelle und erfasst Daten
-- @generated
EXECUTE AS USER = 'stella';
CREATE TABLE Warehouse.lt_stella_test (id INT);
INSERT INTO Warehouse.lt_stella_test VALUES (1);
REVERT;
GO

-- @step 7. Übersicht der Berechtigungen (Basis für die CRUD-Matrix)
-- @generated
SELECT pr.name AS Benutzer, pe.state_desc, pe.permission_name,
       OBJECT_SCHEMA_NAME(pe.major_id) AS Schema_, OBJECT_NAME(pe.major_id) AS Objekt, pe.class_desc
FROM sys.database_permissions pe
JOIN sys.database_principals pr ON pr.principal_id = pe.grantee_principal_id
WHERE pr.name IN ('ethan', 'stella');
GO


-- =============================================================================
-- @exercise 13 Tag 3 · Row Level Security
-- @source https://m106.ict-bz.ch/tag-3/datensicherheit/row-level-security
-- @database WideWorldImporters
-- =============================================================================

-- @step Testvorbereitung: RLS früherer Durchläufe entfernen
DROP SECURITY POLICY IF EXISTS Security.fn_SecurityPredicates;
DROP FUNCTION IF EXISTS Security.fn_SecurityPredicateOrders;
DROP SCHEMA IF EXISTS Security;
DROP USER IF EXISTS Sophia;
DROP USER IF EXISTS Eric;
DROP USER IF EXISTS Kayla;
GO

-- @step Schritt 1: User erstellen
USE WideWorldImporters;

CREATE USER Sophia WITHOUT LOGIN;
CREATE USER Eric WITHOUT LOGIN;
CREATE USER Kayla WITHOUT LOGIN;

GRANT SELECT ON Sales.Orders TO Sophia;
GRANT SELECT ON Sales.Orders TO Eric;
GRANT SELECT ON Sales.Orders TO Kayla;
GO

-- @step Schritt 2: Prädikats-Funktion
CREATE SCHEMA Security;
GO

CREATE FUNCTION Security.fn_SecurityPredicateOrders(@personID int)
RETURNS TABLE
WITH SCHEMABINDING
AS
RETURN (SELECT 1 AS fn_SecurityPredicateOrders_Result
        FROM Application.People
        WHERE @personID = PersonID
        AND PreferredName = USER_NAME()
        AND IsSalesperson = 1);
GO

-- @step Schritt 3: Sicherheits-Policy
CREATE SECURITY POLICY Security.fn_SecurityPredicates
ADD FILTER PREDICATE Security.fn_SecurityPredicateOrders(SalespersonPersonID)
ON Sales.Orders
WITH (STATE = ON);
GO

-- @step Schritt 4: als Sophia, Eric und Kayla testen
EXECUTE AS USER = 'Sophia';
SELECT * FROM Sales.Orders;
REVERT;

EXECUTE AS USER = 'Eric';
SELECT * FROM Sales.Orders;
REVERT;

EXECUTE AS USER = 'Kayla';
SELECT * FROM Sales.Orders;
REVERT;
GO

-- @step Policy aus- und wieder einschalten
SELECT * FROM Sales.Orders;

ALTER SECURITY POLICY Security.fn_SecurityPredicates
WITH (STATE = OFF);

SELECT * FROM Sales.Orders;

ALTER SECURITY POLICY Security.fn_SecurityPredicates
WITH (STATE = ON);
GO

-- @step Schritt 5: aufräumen
DROP SECURITY POLICY Security.fn_SecurityPredicates
DROP FUNCTION Security.fn_SecurityPredicateOrders
DROP USER Sophia;
DROP USER Eric;
DROP USER Kayla;
GO
DROP SCHEMA Security;
GO


-- =============================================================================
-- @exercise 14 Tag 3 · Dynamic Data Masking
-- @source https://m106.ict-bz.ch/tag-3/datensicherheit/verschluesselung-1
-- @database WideWorldImporters
-- =============================================================================

-- @step Testvorbereitung: ethan sicherstellen, alte Maskierungen entfernen
-- @generated
IF USER_ID('ethan') IS NULL
BEGIN
    CREATE USER ethan WITHOUT LOGIN;
    ALTER ROLE db_datareader ADD MEMBER ethan;
END
IF EXISTS (SELECT 1 FROM sys.masked_columns WHERE object_id = OBJECT_ID('Application.People') AND name = 'LogonName')
    ALTER TABLE Application.People ALTER COLUMN LogonName DROP MASKED;
IF EXISTS (SELECT 1 FROM sys.masked_columns WHERE object_id = OBJECT_ID('Application.People') AND name = 'PhoneNumber')
    ALTER TABLE Application.People ALTER COLUMN PhoneNumber DROP MASKED;
GO

-- @step 1. LogonName maskieren
-- @generated
ALTER TABLE Application.People
ALTER COLUMN LogonName ADD MASKED WITH (FUNCTION = 'email()');
GO

-- @step 2. Maskierung als ethan prüfen
-- @generated
EXECUTE AS USER = 'ethan';
SELECT TOP 10 PersonID, FullName, LogonName FROM Application.People;
REVERT;
SELECT TOP 10 PersonID, FullName, LogonName FROM Application.People;
GO

-- @step 3. Maskierung entfernen
-- @generated
ALTER TABLE Application.People ALTER COLUMN LogonName DROP MASKED;
GO

-- @step 4. Optional: Telefonnummer mit Custom String maskieren
ALTER TABLE Application.People
 ALTER COLUMN PhoneNumber ADD MASKED WITH (FUNCTION = 'partial(1,"XXXXXXX",0)')
GO
EXECUTE AS USER = 'ethan';
SELECT TOP 10 FullName, PhoneNumber FROM Application.People;
REVERT;
GO
ALTER TABLE Application.People ALTER COLUMN PhoneNumber DROP MASKED;
GO

-- @step Aufräumen: Logins und User aus den Sicherheitsaufgaben entfernen
-- @generated
DROP TABLE IF EXISTS Warehouse.lt_stella_test;
DROP USER IF EXISTS ethan;
DROP USER IF EXISTS stella;
IF SUSER_ID('ethan') IS NOT NULL DROP LOGIN ethan;
IF SUSER_ID('stella') IS NOT NULL DROP LOGIN stella;
GO


-- =============================================================================
-- @exercise 15 Tag 3 · Verschlüsselung
-- @source https://m106.ict-bz.ch/tag-3/datensicherheit/verschluesselung
-- @database WideWorldImporters
-- =============================================================================

-- @step Testvorbereitung: Schlüssel und Spalten früherer Durchläufe entfernen
-- @generated
IF COL_LENGTH('Purchasing.Suppliers', 'EncryptedBAN') IS NOT NULL
    ALTER TABLE Purchasing.Suppliers DROP COLUMN EncryptedBAN;
IF COL_LENGTH('Sales.CustomerTransactions', 'EncryptedCustomerID') IS NOT NULL
    ALTER TABLE Sales.CustomerTransactions DROP COLUMN EncryptedCustomerID;
IF EXISTS (SELECT 1 FROM sys.symmetric_keys WHERE name = 'SSN_Key_01')
    DROP SYMMETRIC KEY SSN_Key_01;
IF EXISTS (SELECT 1 FROM sys.certificates WHERE name = 'SuppliersBAN')
    DROP CERTIFICATE SuppliersBAN;
IF EXISTS (SELECT 1 FROM sys.dm_database_encryption_keys WHERE database_id = DB_ID('WideWorldImporters'))
    DROP DATABASE ENCRYPTION KEY;
GO
USE master;
IF EXISTS (SELECT 1 FROM sys.certificates WHERE name = 'myservercert')
    DROP CERTIFICATE myservercert;
GO

-- @step TDE: Master Key und Zertifikat in master
USE master;
GO
IF NOT EXISTS (SELECT 1 FROM sys.symmetric_keys WHERE name = '##MS_DatabaseMasterKey##')
    CREATE MASTER KEY ENCRYPTION BY PASSWORD = '123_My_VeryStrong_Password!';
GO
CREATE CERTIFICATE myservercert WITH SUBJECT = 'my key certificate';
GO

-- @step TDE: Database Encryption Key (in Express nicht unterstützt)
-- @expect any
USE WideWorldImporters;
GO
CREATE DATABASE ENCRYPTION KEY
WITH ALGORITHM = AES_256
ENCRYPTION BY SERVER CERTIFICATE myservercert ;
GO

-- @step TDE: Verschlüsselung aktivieren (in Express nicht unterstützt)
-- @expect error
ALTER DATABASE WideWorldImporters
SET ENCRYPTION ON;
GO

-- @step TDE: aufräumen
-- @generated
USE WideWorldImporters;
IF EXISTS (SELECT 1 FROM sys.dm_database_encryption_keys WHERE database_id = DB_ID('WideWorldImporters'))
    DROP DATABASE ENCRYPTION KEY;
GO
USE master;
DROP CERTIFICATE myservercert;
GO

-- @step Spalten: Master Key, Zertifikat und symmetrischer Key
USE WideWorldImporters;
IF NOT EXISTS (SELECT 1 FROM sys.symmetric_keys WHERE name = '##MS_DatabaseMasterKey##')
    CREATE MASTER KEY ENCRYPTION BY PASSWORD = '123_MyComplexPassword';
GO
CREATE CERTIFICATE SuppliersBAN
   WITH SUBJECT = 'Suppliers Bank Account Number';
GO
CREATE SYMMETRIC KEY SSN_Key_01
    WITH ALGORITHM = AES_256
    ENCRYPTION BY CERTIFICATE SuppliersBAN;
GO

-- @step Spalten: Bankkontonummern der Lieferanten verschlüsseln
ALTER TABLE Purchasing.Suppliers
    ADD EncryptedBAN varbinary(128);
GO
OPEN SYMMETRIC KEY SSN_Key_01
   DECRYPTION BY CERTIFICATE SuppliersBAN;
UPDATE Purchasing.Suppliers
SET EncryptedBAN = EncryptByKey(Key_GUID('SSN_Key_01'), BankAccountNumber);
GO
SELECT BankAccountNumber, EncryptedBAN
    AS 'Encrypted Bank Account Number',
    CONVERT(nvarchar, DecryptByKey(EncryptedBAN))
    AS 'Decrypted Bank Account Number'
    FROM Purchasing.Suppliers;
GO
CLOSE SYMMETRIC KEY SSN_Key_01;
GO

-- @step Aufgabe 1: CustomerID in CustomerTransactions verschlüsseln
-- @generated
ALTER TABLE Sales.CustomerTransactions ADD EncryptedCustomerID varbinary(128);
GO
OPEN SYMMETRIC KEY SSN_Key_01 DECRYPTION BY CERTIFICATE SuppliersBAN;
UPDATE Sales.CustomerTransactions
SET EncryptedCustomerID = EncryptByKey(Key_GUID('SSN_Key_01'), CONVERT(varchar(20), CustomerID));
CLOSE SYMMETRIC KEY SSN_Key_01;
GO

-- @step Aufgabe 2: Entschlüsselung prüfen
-- @generated
OPEN SYMMETRIC KEY SSN_Key_01 DECRYPTION BY CERTIFICATE SuppliersBAN;
SELECT TOP 20 CustomerID, CONVERT(varchar(20), DecryptByKey(EncryptedCustomerID)) AS Entschluesselt
FROM Sales.CustomerTransactions;
SELECT COUNT(*) AS Abweichungen
FROM Sales.CustomerTransactions
WHERE CONVERT(varchar(20), DecryptByKey(EncryptedCustomerID)) <> CONVERT(varchar(20), CustomerID);
CLOSE SYMMETRIC KEY SSN_Key_01;
GO

-- @step Aufräumen: Spalten und Schlüssel entfernen
-- @generated
ALTER TABLE Purchasing.Suppliers DROP COLUMN EncryptedBAN;
ALTER TABLE Sales.CustomerTransactions DROP COLUMN EncryptedCustomerID;
DROP SYMMETRIC KEY SSN_Key_01;
DROP CERTIFICATE SuppliersBAN;
GO


-- =============================================================================
-- @exercise 16 Tag 4 · Funktionen
-- @source https://m106.ict-bz.ch/tag-4/funktionen
-- @database WideWorldImporters
-- =============================================================================

-- @step 1. Gross- und Kleinbuchstaben
-- @generated
SELECT UPPER(StockItemName) AS StockItemName, LOWER(MarketingComments) AS MarketingComments
FROM Warehouse.StockItems;
GO

-- @step 2. Passwort-Liste
-- @generated
SELECT CustomerID, CustomerName,
       LOWER(LEFT(CustomerName, 4)) + CAST(100 + ABS(CHECKSUM(NEWID())) % 900 AS varchar(3)) AS Passwort
FROM Sales.Customers;
GO

-- @step 3. Datum und Uhrzeit des Servers
-- @generated
-- @log
SELECT GETDATE() AS Jetzt, SYSDATETIME() AS JetztGenau, SYSDATETIMEOFFSET() AS MitZeitzone;
GO

-- @step 4. Bestellungen 2013 mit Monat und deutschem Datum
-- @generated
SELECT OrderID, MONTH(OrderDate) AS Monat, DATENAME(month, OrderDate) AS Monatsname,
       CONVERT(varchar(10), OrderDate, 104) AS Datum
FROM Sales.Orders
WHERE YEAR(OrderDate) = 2013;
GO

-- @step 5. Kredit-Limit
-- @generated
SELECT CustomerName, ISNULL(CAST(CreditLimit AS varchar(20)), 'Kein Kredit-Limit') AS KreditLimit
FROM Sales.Customers;
GO

-- @step 6. Neue Kundenkonten pro Jahr
-- @generated
SELECT YEAR(AccountOpenedDate) AS Jahr, COUNT(*) AS NeueKunden
FROM Sales.Customers
GROUP BY YEAR(AccountOpenedDate)
ORDER BY Jahr;
GO


-- =============================================================================
-- @exercise 17 Tag 4 · Datenbankabfragen optimieren (Index)
-- @source https://m106.ict-bz.ch/tag-4/datenbankabfragen-optimieren/aufgabe
-- @database WideWorldImporters
-- =============================================================================

-- @step Testvorbereitung: Index früherer Durchläufe entfernen
DROP INDEX IF EXISTS IX_Invoices_InvoiceDate ON Sales.Invoices;
GO

-- @step 1+2. Abfrage und geschätzter Ausführungsplan
SELECT InvoiceID FROM Sales.Invoices WHERE InvoiceDate = '2014-03-15';
GO
SET SHOWPLAN_XML ON;
GO
SELECT InvoiceID FROM Sales.Invoices WHERE InvoiceDate = '2014-03-15';
GO
SET SHOWPLAN_XML OFF;
GO

-- @step 3. Index auf InvoiceDate erstellen
-- @generated
CREATE INDEX IX_Invoices_InvoiceDate ON Sales.Invoices (InvoiceDate);
GO

-- @step 4. Ausführungsplan erneut
SET SHOWPLAN_XML ON;
GO
SELECT InvoiceID FROM Sales.Invoices WHERE InvoiceDate = '2014-03-15';
GO
SET SHOWPLAN_XML OFF;
GO
SET STATISTICS PROFILE ON;
GO
SELECT InvoiceID FROM Sales.Invoices WHERE InvoiceDate = '2014-03-15';
GO
SET STATISTICS PROFILE OFF;
GO

-- @step Aufräumen: Index entfernen
-- @generated
DROP INDEX IF EXISTS IX_Invoices_InvoiceDate ON Sales.Invoices;
GO


-- =============================================================================
-- @exercise 18 Tag 4 · Datenbanksicherung (WWI)
-- @source https://m106.ict-bz.ch/tag-4/datenbanksicherung
-- =============================================================================

-- @step Testvorbereitung: Wiederherstellungsmodell vollständig
-- @generated
ALTER DATABASE WideWorldImporters SET RECOVERY FULL;
GO

-- @step Theorie-Pfad unter Windows (existiert im Container nicht)
-- @expect error
BACKUP DATABASE [WideWorldImporters]
TO DISK = N'C:\Program Files\Microsoft SQL Server\MSSQL16.MSSQLSERVER\MSSQL\Backup\WideWorldImporters.bak'
WITH NOFORMAT, NOINIT, NAME = N'WideWorldImporters vollständige Datenbanksicherung', SKIP, STATS = 10
GO

-- @step Vollständige Sicherung (Linux-Pfad)
-- @generated
-- INIT instead of the course's NOINIT: NOINIT appends a new backup set to the
-- file every time and lets it grow without limit.
BACKUP DATABASE [WideWorldImporters]
TO DISK = N'/var/opt/mssql/data/WideWorldImporters.bak'
WITH FORMAT, INIT, NAME = N'WideWorldImporters vollständige Datenbanksicherung', STATS = 10
GO

-- @step Differenzielle Sicherung
-- @generated
BACKUP DATABASE [WideWorldImporters]
TO DISK = N'/var/opt/mssql/data/WideWorldImporters_DIFF.bak'
WITH DIFFERENTIAL, INIT;
GO

-- @step Transaktionsprotokoll-Sicherung
-- @generated
BACKUP LOG [WideWorldImporters]
TO DISK = N'/var/opt/mssql/data/WideWorldImporters_LOG.trn'
WITH INIT, NAME = N'WideWorldImporters_Log'
GO

-- @step Wiederherstellen aus der vollständigen Sicherung
-- @generated
USE master;
ALTER DATABASE WideWorldImporters SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
RESTORE DATABASE [WideWorldImporters]
FROM DISK = N'/var/opt/mssql/data/WideWorldImporters.bak'
WITH REPLACE, STATS = 10;
GO
ALTER DATABASE WideWorldImporters SET MULTI_USER;
GO

-- @step Kontrolle nach dem Restore
-- @log
SELECT name, state_desc, recovery_model_desc, user_access_desc FROM sys.databases WHERE name = 'WideWorldImporters';
SELECT COUNT(*) AS AnzahlBestellungen FROM WideWorldImporters.Sales.Orders;
GO

-- @step Aufräumen: Wiederherstellungsmodell einfach
-- @generated
ALTER DATABASE WideWorldImporters SET RECOVERY SIMPLE;
GO


-- =============================================================================
-- @exercise 19 Tag 4 · SQL Projektarbeit (Northwind)
-- @source https://m106.ict-bz.ch/tag-4/projektarbeit
-- =============================================================================

-- @step Testvorbereitung: Northwind und Login test entfernen
USE master;
IF DB_ID('Northwind') IS NOT NULL
BEGIN
    ALTER DATABASE Northwind SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE Northwind;
END
IF SUSER_ID('test') IS NOT NULL DROP LOGIN test;
GO

-- @step Aufgabe 1: Northwind aus dem Kurs-Script erstellen
-- @include northwind/Northwind-SQLServer.sql

-- @step Aufgabe 2: Backup
-- @generated
USE master;
BACKUP DATABASE Northwind TO DISK = N'/var/opt/mssql/data/Northwind.bak' WITH FORMAT, INIT;
GO

-- @step Aufgabe 3: löschen und wiederherstellen
-- @generated
USE master;
DROP DATABASE Northwind;
GO
RESTORE DATABASE Northwind FROM DISK = N'/var/opt/mssql/data/Northwind.bak';
GO

-- @step Aufgabe 4: Datentypen der Produktetabelle
-- @generated
USE Northwind;
EXEC sp_columns @table_name = N'Products';
EXEC sp_help 'dbo.Products';
GO

-- @step Aufgabe 5: Schema hr und Tabelle payroll_accounting
-- @generated
CREATE SCHEMA hr;
GO
CREATE TABLE hr.payroll_accounting (title NVARCHAR(30), salary MONEY);
INSERT INTO hr.payroll_accounting (title, salary) VALUES
(N'Inside Sales Coordinator', 80000),
(N'Vice President, Sales', 100000),
(N'Sales Representative', 80000),
(N'Sales Manager', 90000);
GO

-- @step Aufgabe 6: View lohnuebersicht
-- @generated
CREATE VIEW lohnuebersicht AS
SELECT e.FirstName, e.LastName, p.salary AS Grundlohn,
       e.HireDate,
       DATEDIFF(month, e.HireDate, GETDATE()) AS MonateSeitAnstellung,
       DATEDIFF(month, e.HireDate, GETDATE()) * 30 AS KumulierteLohnerhoehung,
       CASE WHEN YEAR(e.HireDate) = 1993 THEN DATEDIFF(year, e.HireDate, GETDATE()) * 1000 ELSE 0 END AS KumulierterBonus
FROM dbo.Employees e
JOIN hr.payroll_accounting p ON p.title = e.Title;
GO
SELECT * FROM lohnuebersicht;
GO

-- @step Aufgabe 7: Spalte valuation
-- @generated
ALTER TABLE Employees ADD valuation CHAR(1) NOT NULL
    CONSTRAINT DF_Employees_valuation DEFAULT 'B'
    CONSTRAINT CK_Employees_valuation CHECK (valuation IN ('A', 'B', 'C', 'D'));
GO
UPDATE Employees SET valuation = 'A' WHERE FirstName = 'Nancy' AND LastName = 'Davolio';
UPDATE Employees SET valuation = 'C' WHERE FirstName = 'Robert' AND LastName = 'King';
GO

-- @step Aufgabe 8: valuation in rating umbenennen
-- @generated
ALTER TABLE Employees DROP CONSTRAINT CK_Employees_valuation;
EXEC sp_rename 'Employees.valuation', 'rating', 'COLUMN';
ALTER TABLE Employees ADD CONSTRAINT CK_Employees_rating CHECK (rating IN ('A', 'B', 'C', 'D'));
GO

-- @step Aufgabe 9: Tabelle umbenennen
-- @generated
EXEC sp_rename 'hr.payroll_accounting', 'salaries';
GO

-- @step Aufgabe 10-13: products_backup kopieren, löschen, leeren, entfernen
-- @generated
SELECT * INTO products_backup FROM Products;
GO
BEGIN TRANSACTION;
DELETE FROM products_backup;
ROLLBACK TRANSACTION;
SELECT COUNT(*) AS AnzahlNachRollback FROM products_backup;
GO
TRUNCATE TABLE products_backup;
GO
DROP TABLE products_backup;
GO

-- @step Aufgabe 14: Änderung mit MERGE rückgängig machen
-- @generated
SELECT * INTO products_backup FROM Products;
UPDATE Products SET ProductName = N'Chai Tee' WHERE ProductID = 1;
SELECT ProductID, ProductName FROM Products WHERE ProductID = 1;
GO
MERGE Products AS t
USING products_backup AS s ON t.ProductID = s.ProductID
WHEN MATCHED AND t.ProductName <> s.ProductName
    THEN UPDATE SET t.ProductName = s.ProductName;
SELECT ProductID, ProductName FROM Products WHERE ProductID = 1;
GO

-- @step Aufgabe 15: Login test mit Leserechten
-- @generated
USE master;
CREATE LOGIN test WITH PASSWORD = 'M106_Test!2024';
USE Northwind;
CREATE USER test FOR LOGIN test;
ALTER ROLE db_datareader ADD MEMBER test;
GO
EXECUTE AS USER = 'test';
SELECT TOP 5 ProductID, ProductName FROM Products;
REVERT;
GO

-- @step Aufgabe 15: test darf nicht schreiben
-- @generated
-- @expect error
EXECUTE AS USER = 'test';
UPDATE Products SET UnitPrice = UnitPrice WHERE ProductID = 1;
REVERT;
GO

-- @step Aufgabe 16: UPDATE-Recht auf Products
-- @generated
GRANT UPDATE ON Products TO test;
GO
EXECUTE AS USER = 'test';
UPDATE Products SET UnitPrice = UnitPrice WHERE ProductID = 1;
REVERT;
GO

-- @step Aufgabe 17: Rechte entziehen, Employees ins Schema hr, nur hr lesen
-- @generated
REVOKE UPDATE ON Products FROM test;
ALTER ROLE db_datareader DROP MEMBER test;
ALTER SCHEMA hr TRANSFER dbo.Employees;
GRANT SELECT ON SCHEMA::hr TO test;
GO
EXECUTE AS USER = 'test';
SELECT TOP 5 FirstName, LastName FROM hr.Employees;
REVERT;
GO

-- @step Aufgabe 17: test darf Products nicht mehr lesen
-- @generated
-- @expect error
EXECUTE AS USER = 'test';
SELECT TOP 5 ProductName FROM dbo.Products;
REVERT;
GO

-- @step Aufgabe 18: Lohn maskieren
-- @generated
ALTER TABLE hr.salaries ALTER COLUMN salary ADD MASKED WITH (FUNCTION = 'default()');
GO
EXECUTE AS USER = 'test';
SELECT * FROM hr.salaries;
REVERT;
GO

-- @step Aufgabe 19: Umsatz 1997 mit Rabatt
-- @generated
SELECT SUM(od.UnitPrice * od.Quantity * (1 - od.Discount)) AS Umsatz1997
FROM [Order Details] od
JOIN Orders o ON o.OrderID = od.OrderID
WHERE YEAR(o.OrderDate) = 1997;
GO

-- @step Aufgabe 20: Bestellsumme pro Kunde
-- @generated
SELECT c.CustomerID, c.CompanyName, SUM(od.UnitPrice * od.Quantity) AS Bestellsumme
FROM Customers c
JOIN Orders o ON o.CustomerID = c.CustomerID
JOIN [Order Details] od ON od.OrderID = o.OrderID
GROUP BY c.CustomerID, c.CompanyName
ORDER BY Bestellsumme DESC;
GO

-- @step Aufgabe 21: Lieferanten mit mehr als 4 Produkten
-- @generated
SELECT s.SupplierID, s.CompanyName, COUNT(*) AS AnzahlProdukte
FROM Suppliers s
JOIN Products p ON p.SupplierID = s.SupplierID
GROUP BY s.SupplierID, s.CompanyName
HAVING COUNT(*) > 4;
GO

-- @step Aufgabe 22: meiste Tofu-Verkäufe
-- @generated
SELECT TOP 1 e.FirstName, e.LastName, SUM(od.Quantity) AS AnzahlTofu
FROM hr.Employees e
JOIN Orders o ON o.EmployeeID = e.EmployeeID
JOIN [Order Details] od ON od.OrderID = o.OrderID
JOIN Products p ON p.ProductID = od.ProductID
WHERE p.ProductName = 'Tofu'
GROUP BY e.FirstName, e.LastName
ORDER BY AnzahlTofu DESC;
GO

-- @step Aufgabe 23-26: Auswertungen zu den Mitarbeitern
-- @generated
SELECT TOP 1 LastName FROM hr.Employees ORDER BY HireDate ASC;
SELECT LOWER(LEFT(LastName, 3) + LEFT(FirstName, 3)) AS Username FROM hr.Employees;
SELECT EmployeeID, (YEAR(HireDate) + MONTH(HireDate) + DAY(HireDate)) * EmployeeID AS Personalnummer FROM hr.Employees;
SELECT FirstName, LastName,
       DATEDIFF(year, BirthDate, GETDATE())
       - CASE WHEN DATEADD(year, DATEDIFF(year, BirthDate, GETDATE()), BirthDate) > GETDATE() THEN 1 ELSE 0 END AS Alter_
FROM hr.Employees;
GO

-- @step Aufgabe 27: Index auf ProductName analysieren, löschen, neu erstellen
-- @generated
SET SHOWPLAN_XML ON;
GO
SELECT ProductName FROM Products;
GO
SET SHOWPLAN_XML OFF;
GO
DROP INDEX ProductName ON Products;
GO
SET SHOWPLAN_XML ON;
GO
SELECT ProductName FROM Products;
GO
SET SHOWPLAN_XML OFF;
GO
CREATE INDEX ProductName ON Products (ProductName);
GO


-- =============================================================================
-- @exercise 20 Tag 5 · Aufgaben Programmierung (Northwind)
-- @source https://m106.ict-bz.ch/tag-5/aufgaben-datenbank-programmierung
-- =============================================================================

-- @step Testvorbereitung: Northwind frisch erstellen
-- @include northwind/Northwind-SQLServer.sql

-- @step Funktion: Begrüssung nach Tageszeit
-- @generated
USE Northwind;
GO
CREATE FUNCTION dbo.fn_Begruessung (@Name NVARCHAR(50))
RETURNS NVARCHAR(100)
AS
BEGIN
    DECLARE @Stunde INT = DATEPART(hour, GETDATE());
    RETURN CASE
               WHEN @Stunde < 12 THEN N'Guten Morgen, '
               WHEN @Stunde < 17 THEN N'Guten Tag, '
               ELSE N'Guten Abend, '
           END + @Name + N'!';
END;
GO
SELECT dbo.fn_Begruessung(N'René') AS Begruessung;
GO

-- @step Funktion: Differenz zum aktuellen Jahr
-- @generated
CREATE FUNCTION dbo.fn_JahresDifferenz (@Jahr INT)
RETURNS INT
AS
BEGIN
    RETURN @Jahr - YEAR(GETDATE());
END;
GO
SELECT dbo.fn_JahresDifferenz(2000) AS Vergangenheit, dbo.fn_JahresDifferenz(2050) AS Zukunft;
GO

-- @step Funktion: genaues Alter
-- @generated
CREATE FUNCTION dbo.fn_Alter (@Geburtstag DATE)
RETURNS NVARCHAR(50)
AS
BEGIN
    DECLARE @Heute DATE = CAST(GETDATE() AS date);
    DECLARE @Jahre INT = DATEDIFF(year, @Geburtstag, @Heute);
    IF DATEADD(year, @Jahre, @Geburtstag) > @Heute SET @Jahre = @Jahre - 1;
    DECLARE @Tage INT = DATEDIFF(day, DATEADD(year, @Jahre, @Geburtstag), @Heute);
    RETURN CONCAT(@Jahre, N' Jahre und ', @Tage, N' Tage');
END;
GO
SELECT dbo.fn_Alter('20070615') AS Alter_;
GO

-- @step Funktion: zufälliger Angestellter
-- @generated
-- NEWID() and RAND() are not allowed inside a function, so the random
-- value comes from a view.
CREATE VIEW dbo.v_Zufall AS SELECT RAND() AS Zahl;
GO
CREATE FUNCTION dbo.fn_ZufallsAngestellter ()
RETURNS NVARCHAR(40)
AS
BEGIN
    DECLARE @Anzahl INT = (SELECT COUNT(*) FROM dbo.Employees);
    DECLARE @Zufall FLOAT = (SELECT Zahl FROM dbo.v_Zufall);
    DECLARE @Name NVARCHAR(40);
    SELECT @Name = FirstName + N' ' + LastName
    FROM dbo.Employees
    ORDER BY EmployeeID
    OFFSET CAST(FLOOR(@Zufall * @Anzahl) AS INT) ROWS FETCH NEXT 1 ROWS ONLY;
    RETURN @Name;
END;
GO
SELECT dbo.fn_ZufallsAngestellter() AS Angestellter;
GO

-- @step Prozedur: erste 10 Zeilen einer Tabelle
-- @generated
CREATE PROCEDURE dbo.sp_Top10 @Tabelle NVARCHAR(256)
AS
BEGIN
    DECLARE @ObjectID INT = OBJECT_ID(@Tabelle);
    IF @ObjectID IS NULL
    BEGIN
        SELECT N'Tabelle nicht gefunden: ' + @Tabelle AS Meldung;
        RETURN;
    END
    DECLARE @Spalte SYSNAME = (SELECT TOP 1 name FROM sys.columns WHERE object_id = @ObjectID ORDER BY column_id);
    DECLARE @Sql NVARCHAR(MAX) =
        N'SELECT TOP (10) * FROM ' + QUOTENAME(OBJECT_SCHEMA_NAME(@ObjectID)) + N'.' + QUOTENAME(OBJECT_NAME(@ObjectID))
        + N' ORDER BY ' + QUOTENAME(@Spalte) + N' DESC';
    EXEC sp_executesql @Sql;
END;
GO
EXEC dbo.sp_Top10 'dbo.Orders';
EXEC dbo.sp_Top10 'dbo.Products';
GO

-- @step Prozedur: Anzahl Produkte einer Kategorie (RETURN)
-- @generated
CREATE PROCEDURE dbo.sp_AnzahlProdukte @CategoryID INT
AS
BEGIN
    DECLARE @Anzahl INT = (SELECT COUNT(*) FROM dbo.Products WHERE CategoryID = @CategoryID);
    RETURN @Anzahl;
END;
GO
DECLARE @Resultat INT;
EXEC @Resultat = dbo.sp_AnzahlProdukte @CategoryID = 1;
SELECT @Resultat AS AnzahlProdukte;
GO

-- @step Prozedur: Anzahl Zeilen pro Tabelle (#anz)
-- @generated
CREATE PROCEDURE dbo.sp_ZeilenProTabelle
AS
BEGIN
    SET NOCOUNT ON;
    CREATE TABLE #anz (Tabelle NVARCHAR(256), Anzahl INT);
    DECLARE @Schema SYSNAME, @Name SYSNAME, @Sql NVARCHAR(MAX);
    DECLARE tabellen CURSOR LOCAL FAST_FORWARD FOR
        SELECT TABLE_SCHEMA, TABLE_NAME FROM INFORMATION_SCHEMA.TABLES WHERE TABLE_TYPE = 'BASE TABLE';
    OPEN tabellen;
    FETCH NEXT FROM tabellen INTO @Schema, @Name;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @Sql = N'INSERT INTO #anz SELECT @n, COUNT(*) FROM ' + QUOTENAME(@Schema) + N'.' + QUOTENAME(@Name);
        EXEC sp_executesql @Sql, N'@n NVARCHAR(256)', @n = @Name;
        FETCH NEXT FROM tabellen INTO @Schema, @Name;
    END
    CLOSE tabellen;
    DEALLOCATE tabellen;
    SELECT * FROM #anz ORDER BY Anzahl DESC;
END;
GO
EXEC dbo.sp_ZeilenProTabelle;
GO

-- @step Prozedur: Bestellungen eines Gebiets
-- @generated
CREATE PROCEDURE dbo.sp_BestellungenGebiet @Gebiet NVARCHAR(50)
AS
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM dbo.Orders o
        JOIN dbo.EmployeeTerritories et ON et.EmployeeID = o.EmployeeID
        JOIN dbo.Territories t ON t.TerritoryID = et.TerritoryID
        WHERE t.TerritoryDescription = @Gebiet)
    BEGIN
        SELECT N'Keine Kunden im Gebiet ' + @Gebiet AS Meldung;
        RETURN;
    END
    SELECT o.OrderID, p.ProductName, t.TerritoryDescription
    FROM dbo.Orders o
    JOIN dbo.[Order Details] od ON od.OrderID = o.OrderID
    JOIN dbo.Products p ON p.ProductID = od.ProductID
    JOIN dbo.EmployeeTerritories et ON et.EmployeeID = o.EmployeeID
    JOIN dbo.Territories t ON t.TerritoryID = et.TerritoryID
    WHERE t.TerritoryDescription = @Gebiet;
END;
GO
EXEC dbo.sp_BestellungenGebiet N'Boston';
EXEC dbo.sp_BestellungenGebiet N'Luzern';
GO

-- @step Prozedur: neuer Spediteur
-- @generated
CREATE PROCEDURE dbo.sp_NeuerSpediteur @CompanyName NVARCHAR(100), @Phone NVARCHAR(100) = NULL
AS
BEGIN
    IF LEN(@CompanyName) > 40 OR LEN(ISNULL(@Phone, N'')) > 24
    BEGIN
        SELECT N'Parameter zu lang' AS Meldung;
        RETURN;
    END
    INSERT INTO dbo.Shippers (CompanyName, Phone)
    VALUES (@CompanyName, ISNULL(NULLIF(@Phone, N''), N'keine Angabe'));
END;
GO

-- @step Trigger: Meldung nach INSERT in Shippers
-- @generated
CREATE TRIGGER dbo.trg_Shippers_Meldung ON dbo.Shippers
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Name NVARCHAR(40) = (SELECT TOP 1 CompanyName FROM inserted);
    PRINT N'Der neue Spediteur ' + @Name + N' ist erfolgreich gespeichert';
END;
GO

-- @step Trigger: jede DML-Aktion protokollieren
-- @generated
CREATE TABLE dbo.DmlLog (
    LogID INT IDENTITY(1,1) PRIMARY KEY,
    Tabelle SYSNAME NOT NULL,
    Aktion VARCHAR(10) NOT NULL,
    Anzahl INT NOT NULL,
    Benutzer SYSNAME NOT NULL DEFAULT SUSER_SNAME(),
    Zeitpunkt DATETIME2 NOT NULL DEFAULT SYSDATETIME()
);
GO
CREATE TRIGGER dbo.trg_Shippers_Log ON dbo.Shippers
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Ins INT = (SELECT COUNT(*) FROM inserted);
    DECLARE @Del INT = (SELECT COUNT(*) FROM deleted);
    IF @Ins = 0 AND @Del = 0 RETURN;
    INSERT INTO dbo.DmlLog (Tabelle, Aktion, Anzahl)
    VALUES (N'Shippers',
            CASE WHEN @Ins > 0 AND @Del > 0 THEN 'UPDATE' WHEN @Ins > 0 THEN 'INSERT' ELSE 'DELETE' END,
            CASE WHEN @Ins > 0 THEN @Ins ELSE @Del END);
END;
GO

-- @step Prozedur und Trigger testen
-- @generated
EXEC dbo.sp_NeuerSpediteur N'Schweizerische Post', NULL;
EXEC dbo.sp_NeuerSpediteur N'Planzer', N'+41 44 744 64 64';
UPDATE dbo.Shippers SET Phone = N'+41 58 338 11 11' WHERE CompanyName = N'Schweizerische Post';
DELETE FROM dbo.Shippers WHERE CompanyName IN (N'Schweizerische Post', N'Planzer');
SELECT * FROM dbo.DmlLog;
GO


-- =============================================================================
-- @exercise 21 Tag 5 · Zusatzaufgaben: Funktionen für WWI
-- @source https://m106.ict-bz.ch/tag-5/aufgaben-datenbank-programmierung
-- @database WideWorldImporters
-- =============================================================================

-- @step Testvorbereitung: Funktionen früherer Durchläufe entfernen
DROP FUNCTION IF EXISTS dbo.CustomerBadge;
DROP FUNCTION IF EXISTS dbo.fn_TaxTotal;
DROP FUNCTION IF EXISTS dbo.fn_Tax;
DROP FUNCTION IF EXISTS dbo.GeneratePassword;
GO

-- @step Passwort-Generator
-- @generated
CREATE FUNCTION dbo.GeneratePassword (@CustomerID INT, @CustomerName NVARCHAR(100), @PostalCode NVARCHAR(10))
RETURNS NVARCHAR(20)
AS
BEGIN
    DECLARE @Hash NVARCHAR(64) = CONVERT(NVARCHAR(64), HASHBYTES('SHA2_256', CONCAT(@CustomerID, N'|', @CustomerName, N'|', @PostalCode)), 2);
    RETURN LOWER(LEFT(@Hash, 8)) + UPPER(SUBSTRING(@Hash, 9, 4)) + N'!' + RIGHT(@Hash, 3);
END;
GO
SELECT
    CustomerName,
    dbo.GeneratePassword(CustomerId, CustomerName, PostalPostalCode) AS Password
FROM Sales.Customers;
GO

-- @step Tax- und Tax-Total-Funktion
-- @generated
CREATE FUNCTION dbo.fn_Tax (@Quantity INT, @UnitPrice DECIMAL(18,2), @TaxRate DECIMAL(18,3))
RETURNS DECIMAL(18,2)
AS
BEGIN
    RETURN @Quantity * @UnitPrice * @TaxRate / 100;
END;
GO
CREATE FUNCTION dbo.fn_TaxTotal (@OrderID INT)
RETURNS DECIMAL(18,2)
AS
BEGIN
    RETURN (SELECT SUM(dbo.fn_Tax(Quantity, UnitPrice, TaxRate)) FROM Sales.OrderLines WHERE OrderID = @OrderID);
END;
GO
SELECT TOP 20 OrderLineID, dbo.fn_Tax(Quantity, UnitPrice, TaxRate) AS Steuer FROM Sales.OrderLines;
SELECT TOP 20 OrderID, dbo.fn_TaxTotal(OrderID) AS SteuerTotal FROM Sales.Orders ORDER BY OrderID DESC;
GO

-- @step Kunden-Badges
-- @generated
CREATE FUNCTION dbo.CustomerBadge (@CustomerID INT)
RETURNS NVARCHAR(20)
AS
BEGIN
    DECLARE @Umsatz DECIMAL(18,2) = (
        SELECT SUM(ol.Quantity * ol.UnitPrice)
        FROM Sales.Orders o JOIN Sales.OrderLines ol ON ol.OrderID = o.OrderID
        WHERE o.CustomerID = @CustomerID);
    IF @Umsatz IS NULL RETURN N'kein Badge';
    DECLARE @Schnitt DECIMAL(18,2) = (
        SELECT AVG(u) FROM (
            SELECT SUM(ol.Quantity * ol.UnitPrice) AS u
            FROM Sales.Orders o JOIN Sales.OrderLines ol ON ol.OrderID = o.OrderID
            GROUP BY o.CustomerID) AS umsaetze);
    RETURN CASE
               WHEN @Umsatz >= @Schnitt * 1.15 THEN N'Gold'
               WHEN @Umsatz >= @Schnitt * 0.90 THEN N'Silber'
               ELSE N'Bronze'
           END;
END;
GO
SELECT TOP 20 CustomerName, dbo.CustomerBadge(CustomerID) AS [Kunden-Badge]
FROM Sales.Customers;
GO

-- @step Aufräumen: Funktionen entfernen
-- @generated
DROP FUNCTION IF EXISTS dbo.CustomerBadge;
DROP FUNCTION IF EXISTS dbo.fn_TaxTotal;
DROP FUNCTION IF EXISTS dbo.fn_Tax;
DROP FUNCTION IF EXISTS dbo.GeneratePassword;
GO


-- =============================================================================
-- @exercise 22 Tag 5 · Zusatzaufgabe: kleine Bank-Applikation
-- @source https://m106.ict-bz.ch/tag-5/aufgaben-datenbank-programmierung
-- =============================================================================

-- @step Datenbank Musterbank erstellen (Kurs-Script)
DROP DATABASE IF EXISTS Musterbank;
GO
CREATE DATABASE Musterbank;
GO
USE Musterbank;

CREATE TABLE Account (
	AccountID INT IDENTITY(1,1) NOT NULL,
	CustomerName NVARCHAR(200) NOT NULL,
	Currency NCHAR(20) NOT NULL DEFAULT 'CHF',
	AccountBalance MONEY NOT NULL DEFAULT 0,
    PRIMARY KEY (AccountID),
    CONSTRAINT CHK_AccountBalance
        CHECK (AccountBalance >= 0)
);
GO

INSERT INTO Account (CustomerName, AccountBalance) VALUES
('Max Mustermann', 1200),
('Maike Musterfrau', 2100),
('Hans Hinterberger', 1400),
('Jane Doe', 1500);
GO

CREATE TABLE Posting (
    PostingID INT IDENTITY(1,1) NOT NULL,
    AccountID_FK INT NOT NULL,
    Amount MONEY NOT NULL,
    Currency NCHAR(20) NOT NULL DEFAULT 'CHF',
    ExecutionDate DATETIME NOT NULL,
    Notes NVARCHAR(200),
    PRIMARY KEY (PostingID),
    FOREIGN KEY (AccountID_FK) REFERENCES Account(AccountID)
);
GO

-- @step 1. Prozedur deposit_money
-- @generated
CREATE PROCEDURE dbo.deposit_money @AccountID INT, @Amount MONEY
AS
BEGIN
    UPDATE dbo.Account SET AccountBalance = AccountBalance + @Amount WHERE AccountID = @AccountID;
END;
GO
SELECT AccountID, AccountBalance FROM dbo.Account;
EXEC dbo.deposit_money @AccountID = 1, @Amount = 100;
EXEC dbo.deposit_money @AccountID = 2, @Amount = 250;
SELECT AccountID, AccountBalance FROM dbo.Account;
GO

-- @step 2+3. Prozedur transfer_money mit Transaktion, TRY .. CATCH und Fehlerprotokoll
-- @generated
CREATE TABLE dbo.TransferError (
    TransferErrorID INT IDENTITY(1,1) PRIMARY KEY,
    FromAccountID INT, ToAccountID INT, Amount MONEY,
    ErrorMessage NVARCHAR(4000),
    ErrorDate DATETIME NOT NULL DEFAULT GETDATE()
);
GO
CREATE PROCEDURE dbo.transfer_money @FromAccountID INT, @ToAccountID INT, @Amount MONEY
AS
BEGIN
    SET NOCOUNT ON;
    BEGIN TRY
        BEGIN TRANSACTION;
        UPDATE dbo.Account SET AccountBalance = AccountBalance - @Amount WHERE AccountID = @FromAccountID;
        UPDATE dbo.Account SET AccountBalance = AccountBalance + @Amount WHERE AccountID = @ToAccountID;
        COMMIT TRANSACTION;
        SELECT N'Überweisung erfolgreich' AS Meldung;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        INSERT INTO dbo.TransferError (FromAccountID, ToAccountID, Amount, ErrorMessage)
        VALUES (@FromAccountID, @ToAccountID, @Amount, ERROR_MESSAGE());
        SELECT N'ROLLBACK: ' + ERROR_MESSAGE() AS Meldung;
    END CATCH
END;
GO
EXEC dbo.transfer_money 1, 2, 300;
EXEC dbo.transfer_money 3, 4, 999999;
SELECT * FROM dbo.Account;
SELECT * FROM dbo.TransferError;
GO

-- @step 4. Funktion get_posting_text
-- @generated
CREATE FUNCTION dbo.get_posting_text (@Amount MONEY, @AccountID INT, @ForeignAccountID INT = 0)
RETURNS NVARCHAR(400)
AS
BEGIN
    DECLARE @Currency NVARCHAR(20), @Balance MONEY, @Foreign NVARCHAR(200), @Text NVARCHAR(400);
    SELECT @Currency = RTRIM(Currency), @Balance = AccountBalance FROM dbo.Account WHERE AccountID = @AccountID;
    SELECT @Foreign = CustomerName FROM dbo.Account WHERE AccountID = @ForeignAccountID;
    SET @Text = CASE WHEN @Amount >= 0 THEN N'Gutschrift' ELSE N'Lastschrift' END
              + N', Betrag: ' + CONVERT(NVARCHAR(30), @Amount) + N' ' + @Currency
              + N', Kontostand: ' + CONVERT(NVARCHAR(30), @Balance) + N' ' + @Currency;
    IF @Foreign IS NOT NULL
        SET @Text = @Text + CASE WHEN @Amount >= 0 THEN N', von ' ELSE N', zugunsten ' END + @Foreign;
    RETURN @Text;
END;
GO
SELECT dbo.get_posting_text(100, 1, DEFAULT) AS Gutschrift,
       dbo.get_posting_text(-50, 1, 2) AS Lastschrift;
GO

-- @step 5. Trigger für automatische Buchungseinträge
-- @generated
CREATE TRIGGER dbo.trg_Account_Posting ON dbo.Account
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO dbo.Posting (AccountID_FK, Amount, ExecutionDate, Notes)
    SELECT i.AccountID, i.AccountBalance - d.AccountBalance, GETDATE(),
           dbo.get_posting_text(i.AccountBalance - d.AccountBalance, i.AccountID, DEFAULT)
    FROM inserted i
    JOIN deleted d ON d.AccountID = i.AccountID
    WHERE i.AccountBalance <> d.AccountBalance;
END;
GO

-- @step Trigger testen
-- @generated
EXEC dbo.deposit_money 3, 500;
EXEC dbo.deposit_money 4, 75;
EXEC dbo.transfer_money 2, 1, 120;
EXEC dbo.transfer_money 1, 3, 1000000;
SELECT TOP 10 * FROM dbo.Posting ORDER BY PostingID DESC;
SELECT * FROM dbo.TransferError;
GO
