-- Only removes types 20-24 that no medicine uses.
DELETE t FROM dbo.Medicine_Type t
WHERE t.medicine_type_id BETWEEN 20 AND 23
  AND NOT EXISTS (SELECT 1 FROM dbo.Medicine_Master m WHERE m.medicine_type_id = t.medicine_type_id);
