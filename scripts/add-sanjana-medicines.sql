-- Adds the clinic medicine list to Medicine_Master and links it to doctor_id 5 (Dr Sanjana S Desker).
-- Safe to rerun: existing (name + type) rows are reused, existing links are skipped. No stock is added.
-- PRE-REQUISITES: backup taken, migrations 023 + 024 applied (types 10-23), app release live.
-- HOW: leave @commit = 0 first (preview, nothing saved), check the two result sets, then set @commit = 1.
-- Undo: restore the backup taken before running (no undo script).
-- Names were read from a handwritten sheet; uncertain ones are commented out at the bottom: fix, then uncomment.
SET XACT_ABORT ON;
DECLARE @commit BIT = 0;
DECLARE @doctor_id INT = 5;

-- types: 13 Serums, 14 Sunscreen, 15 Face Wash, 16 Shampoo, 17 Soaps, 18 Lip Balm, 19 Hair Colour,
--        1 Tablet (all Orals), 20 Moisturiser, 21 Night Cream, 22 Hair Care, 23 Derma Range (one type per sheet heading)
DECLARE @m TABLE (name NVARCHAR(500) NOT NULL, type_id INT NOT NULL);

-- ORALS
INSERT INTO @m VALUES
 (N'Cp. Tretin Iso 10 mg',1),(N'Cp. Tretin Iso 20 mg',1),(N'Cp. Acnoshed 10 mg',1),(N'Cp. Acnoshed 20 mg',1),
 (N'Cp. Resoten 10 mg',1),(N'Cp. Ethitret 10 mg',1),(N'Tb. Trenoin 10 mg',1),(N'Cp. Nidtroin 10 mg',1),
 (N'Ez Acne Sachets',1),
 (N'Tb. Hhasti 500 mg',1),(N'Cp. K. Dox',1),(N'Tb. Hhcefi 200mg',1),(N'Tb. Pancicare',1),(N'Tb. Pancicare D',1),
 (N'Tab. Hhacelo Plus',1),
 (N'Tb. Rootplex',1),(N'Tb. Hopjoy Man',1),(N'Tb. Hopjoy Women',1),(N'Tb. Proangen Kera',1),(N'Cp. Hhomega',1),
 (N'Tb. Ctw hair',1),(N'Tb. HM Pro-B7',1),
 (N'Tb. Finacet-1',1),(N'Tb. Folbild 2.5mg',1),(N'Tb. Minosk 2.5mg',1),(N'Tb. Minkos 2.5mg',1),(N'Tb. Minkos 1.25mg',1),
 (N'Tb. Zinx',1),(N'Tb. Emmuna Fe',1),(N'Tb. Ironsoul',1),(N'Tb. B12 Gain',1),(N'Tb. Fobit',1),(N'Cp. Kim D3',1),
 (N'Tb. Kal BZ',1),(N'Klm D3 Shot',1),
 -- these 17 sit under the LIP BAM column on the sheet: the clinic wants them in Lip Balm (type 18), tablets included
 (N'Tb. Crision - 6',18),(N'Tb. Kivicort - 6',18),(N'Tb. Sterodef - 6',18),(N'Tb. OBC DA',18),(N'Cp. Accret 400 mg',18),
 (N'Tb. Jetta',18),(N'Tb. Jetta 12',18),(N'Cp. C- Shine +',18),(N'Tb. Klm C 1000',18),(N'Tb. Yuzglow',18),
 (N'Tb. Glutone 1000',18),(N'Tb. Skinaa Vantalite',18),(N'Tb. Lumifair C',18),(N'Tb. Texlite sr',18),(N'Tb. Canthex',18),
 (N'Tb. Peridew',18),
 (N'Zorbax Susp',18),(N'Tb. Hhfexo 120 mg',18),(N'Tb. Fexocet 120 mg',18),(N'Tb. Klm Fx 120 mg',18),(N'Tb. Hhfexo-M',18),
 (N'Tb. Bilatic 20 mg',18),(N'Tb. Ofacitix',18),   -- same column, still under LIP BAM
 (N'Agrhiong shot 120',18),                      -- handwritten, last row of that column: check the spelling
 -- these 9 sit in the DERMA RANGE column (below Thymol Lotion, no new heading): Derma Range (23)
 (N'Cp. Itraful SB 130 mg',23),(N'Cp. Itranext SB 130 mg',23),(N'Cp. Itzhh SB 130 mg',23),(N'Cp. Kitler SB 130 gm',23),
 (N'Cp. Itraful SB 65 mg',23),(N'Cp. Itzhh SB 65 mg',23),(N'Cp. Kitler SB 65 mg',23),(N'Cp. Traod 130mg',23),
 (N'Tb. Cutiflue',23);

-- SUN SCREEN
INSERT INTO @m VALUES
 (N'O Screen',14),(N'Suncote Gel',14),(N'La Shield Gel',14),(N'Blynds Pro Gel',14),(N'Photostable Gold Gel',14),
 (N'Skotos Gel',14),(N'Sunstop Acne Gel',14),(N'Sunstop Silk Gel',14),(N'Sunloc Gel',14),(N'Yuvi Guard Gel',14),
 (N'Roof - 40 Gel',14),(N'Solasafe Tinted Cream',14),(N'Prolite - pdrm + trx Tinted Cream',14),
 (N'Ultra Kromagio Cream',14),(N'Fair Insta Cream',14),(N'UV Doux Blue Light lotion',14),(N'Solarx Aqua Lotion',14),
 (N'Derm Screen Aqua Lotion',14),(N'Venusia unseen lotion',14);

-- MOISTURISER
INSERT INTO @m VALUES
 (N'Nevlon Cream',20),(N'Dewhance Cream',20),(N'Acnemoist BK Cream',20),(N'Acnemoist Cream',20),
 (N'Dermadew Aloe plus',20),(N'Lipidz cream',20),(N'Nevlon Lotion',20),(N'Dewhance Lotion',20),(N'Cuti Repair Lotion',20),
 (N'Cetaphil Lotion',20),(N'Olesoft Ceramed Lotion',20),(N'Atogla cermax Lotion',20),(N'Venusia Acne Lotion',20),
 (N'Ceramed Hydragel',20),(N'Glymax OC',20),(N'Tretiva acm Cream',20),(N'UV Doux OC Lotion',20),
 (N'Aquasoft Day cream',20),(N'Aquasoft FC cream',20),
 (N'Xerolene Max Cream',20),(N'Xerocler Max Cream',20),(N'Aqurea HF Cream',20),(N'Salicure Cream',20),
 (N'Hydronic XP Lotion',20),(N'Membio Lotion',20),(N'Mois UP Lotion',20),(N'Staymoist Lotion',20),
 (N'Ap Gel',20),(N'Nioclean ad',20),(N'My treat Gel',20),(N'Sebogel',20),(N'Rega bpo j',20),
 (N'Triclear - N Cream',20),(N'GA - 12 Cream',20),(N'Glycomen 12 Cream',20),
 (N'Hhile Cream',20),(N'Untan Cream',20);

-- NIGHT CREAM
INSERT INTO @m VALUES
 (N'Kozimax Cream',21),(N'Splite Ultra Cream',21),(N'Lumibright Cream',21),(N'Pigmohyde Plus Cream',21),
 (N'Epibrite Cream',21),(N'Kozilite H Cream',21),(N'Ahalightening Cream',21),(N'Brite Cream',21),
 (N'Glomez Ultra Cream',21),(N'C-mus Cream',21),(N'Pigmocare Ga Cream',21),(N'GA Prime Mask',21),
 (N'Treting Ol Gel Cream',21),(N'Zuvimax Cream',21),(N'Nidglow Cream',21),(N'Azacea - 20 Cream',21),
 (N'Negrilite Cream',21),(N'Relift Eye Cream',21);

-- SERUM
INSERT INTO @m VALUES
 (N'Skinaa Niacinamide Serum',13),(N'Sebonia Serum',13),(N'QB Glow Serum',13),(N'Juveskin 0.5 Serum',13),
 (N'Retijoy Serum',13),(N'Skinaa Azelac Serum',13),(N'Azlclear Serum',13),(N'Briglow Serum',13),
 (N'Kojiglow Serum',13),(N'Skinna AHA BHA Serum',13),(N'Texlite / Tritex Serum',13),(N'Melales Serum',13),
 (N'Absolute Redience Serum',13),(N'Melalite Serum',13),(N'Brilante Max Serum',13),(N'Skinaa Vit-C Serum',13),
 (N'Klm-c Serum',13),(N'Skinhance HA Serum',13),(N'Skinaa Hyaluronic Serum',13),(N'Excyd Serum',13),
 (N'Cetaphil am Serum',13),(N'Cetaphil pm Serum',13);

-- FACE WASH
INSERT INTO @m VALUES
 (N'Dermadew Acne',15),(N'Kimklin',15),(N'Zitsplash',15),(N'Ethglow',15),(N'Jovaa',15),(N'Dermadew',15),
 (N'Cetaphil Cleanser',15),(N'UV Doux Cleanser',15),(N'Desquamar -s',15),(N'Winish',15),(N'Dermadew VG Wash',15);

-- HAIR CARE (own type 22)
INSERT INTO @m VALUES
 (N'Morrf Aqua',22),(N'Mx F 5%',22),(N'Imxla F',22),(N'Minkos F',22),(N'Minkos Roll on',22),(N'Densita MF',22),
 (N'Chekfall',22),(N'Flieth hair F 5%',22),(N'Inbilt F',22),(N'Hairouse - RF',22),(N'Tricnt hs',22),
 (N'Proanagen Solution',22),(N'Prodnagen Stem Advance',22),(N'Kerasia 5%',22),(N'Grey Ex',22);

-- SHAMPOO
INSERT INTO @m VALUES
 (N'Triclenz',16),(N'Dandrex',16),(N'Lafeel',16),(N'Smoothex',16),(N'Hola HFC',16),(N'Kz Plus',16),
 (N'Kentruff',16),(N'Noskurf Daily',16),(N'Hairglaze Conditioner',16),(N'Trichospire Mask',16),
 (N'Matishield Serum',16),(N'Hairence Serum',16);

-- HAIR COLOUR
INSERT INTO @m VALUES (N'Vegetal Bio',19),(N'Keramate Brown',19),(N'Keramate Black',19);

-- DERMA RANGE
INSERT INTO @m VALUES
 (N'Lzhh Lotion',23),(N'Lzhh Cream',23),(N'Ciclofin Cream',23),(N'Fungisoir Px Cream',23),(N'Lulinext',23),
 (N'Zydip - C Lotion',23),(N'Clobrich Cream',23),(N'Hhzole Cream',23),(N'Propysalic NF Ointment',23),(N'Flutijet',23),
 (N'Mupi',23),(N'Cipladine Ointment',23),(N'Fudic BNF Cream',23),(N'Hhfudic Cream',23),(N'Desosoft Cream',23),
 (N'Atonide Cream',23),(N'Kelocepa',23),(N'Vitinext Cream',23),(N'Scarcote Gel',23),(N'Thymol Lotion',23);

-- SOAP
INSERT INTO @m VALUES
 (N'KZ Soap',17),(N'Kenz Soap',17),(N'Nevlon Soap',17),(N'Dermadew Acne Soap',17),(N'Alum Soap',17);

-- LIP BALM
INSERT INTO @m VALUES (N'Chaptex Lip Balm',18),(N'Lipolite',18),(N'Hydronic Lip Serum',18);

-- Second batch (spelling confirmed by the clinic; type = the sheet section each one sits in)
INSERT INTO @m VALUES
 (N'Ekran Osp oral',20),(N'Haar Rid Mois',20),                       -- moisturiser
 (N'Selfy Skin',18),(N'Dry 4 Seure',18),(N'Perlice Cream',18),        -- lip balm block
 (N'Dermadew Shampoo',16),(N'Saldan-FidX Shampoo',16),                -- shampoo
 (N'Calci va nita D3',1),(N'Tb. Skyfiz',18),                          -- Skyfiz: under LIP BAM column
 (N'Eyegile AM PM',21);                                               -- night cream

/* STILL UNCERTAIN (not added): (N'Cp. Hhtrol Tool',?), (N'Dermsoir - F',11),
   (N'Melacilis Cream' [struck out on sheet], ?) */

-- Fail early if types 10-23 are not there yet (migrations 023 + 024).
IF EXISTS (SELECT 1 FROM @m x WHERE NOT EXISTS (SELECT 1 FROM dbo.Medicine_Type t WHERE t.medicine_type_id = x.type_id))
BEGIN RAISERROR('Medicine_Type ids missing: run migrations 023 and 024 first', 16, 1); RETURN; END
IF NOT EXISTS (SELECT 1 FROM dbo.doctor_login WHERE doctor_id = @doctor_id)
BEGIN RAISERROR('Doctor not found', 16, 1); RETURN; END

BEGIN TRAN;

-- Rerun after a type change: move rows added by an earlier run to the new type instead of creating a duplicate.
-- Only rows used by this doctor alone, and only when the new (name + type) is not taken.
UPDATE mm SET medicine_type_id = x.type_id
FROM dbo.Medicine_Master mm
JOIN @m x ON x.name = mm.medicine_name
WHERE mm.medicine_type_id <> x.type_id
  AND EXISTS     (SELECT 1 FROM dbo.Doctor_Medicine d WHERE d.medicine_id = mm.medicine_id AND d.doctor_id = @doctor_id)
  AND NOT EXISTS (SELECT 1 FROM dbo.Doctor_Medicine d WHERE d.medicine_id = mm.medicine_id AND d.doctor_id <> @doctor_id)
  AND NOT EXISTS (SELECT 1 FROM dbo.Medicine_Master o WHERE o.medicine_name = x.name AND o.medicine_type_id = x.type_id);
DECLARE @retyped INT = @@ROWCOUNT;

-- Same name listed twice in this batch with different types would clash on the unique key: keep the first.
INSERT INTO dbo.Medicine_Master (medicine_name, medicine_type_id)
SELECT x.name, x.type_id
FROM (SELECT name, type_id, ROW_NUMBER() OVER (PARTITION BY name, type_id ORDER BY (SELECT 1)) rn FROM @m) x
WHERE x.rn = 1
  AND NOT EXISTS (SELECT 1 FROM dbo.Medicine_Master mm
                  WHERE mm.medicine_name = x.name AND mm.medicine_type_id = x.type_id);
DECLARE @new_master INT = @@ROWCOUNT;

INSERT INTO dbo.Doctor_Medicine (doctor_id, medicine_id, is_active)
SELECT DISTINCT @doctor_id, mm.medicine_id, 1
FROM @m x
JOIN dbo.Medicine_Master mm ON mm.medicine_name = x.name AND mm.medicine_type_id = x.type_id
WHERE NOT EXISTS (SELECT 1 FROM dbo.Doctor_Medicine dm
                  WHERE dm.doctor_id = @doctor_id AND dm.medicine_id = mm.medicine_id);
DECLARE @new_links INT = @@ROWCOUNT;

-- Re-activate links that were soft-deleted earlier.
UPDATE dm SET is_active = 1
FROM dbo.Doctor_Medicine dm
JOIN dbo.Medicine_Master mm ON mm.medicine_id = dm.medicine_id
JOIN @m x ON x.name = mm.medicine_name AND x.type_id = mm.medicine_type_id
WHERE dm.doctor_id = @doctor_id AND dm.is_active = 0;

SELECT (SELECT COUNT(*) FROM @m) AS names_in_script, @retyped AS retyped_existing,
       @new_master AS new_medicine_master_rows, @new_links AS new_doctor_links;
SELECT t.Medi_Type_Name, COUNT(*) AS medicines
FROM @m x JOIN dbo.Medicine_Type t ON t.medicine_type_id = x.type_id
GROUP BY t.Medi_Type_Name ORDER BY t.Medi_Type_Name;

IF @commit = 1 BEGIN COMMIT; PRINT 'COMMITTED'; END
ELSE BEGIN ROLLBACK; PRINT 'PREVIEW ONLY: rolled back. Set @commit = 1 to save.'; END
