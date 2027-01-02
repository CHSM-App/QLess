-- Only removes types 13-19 that no medicine uses yet.
DELETE t FROM dbo.Medicine_Type t
WHERE t.medicine_type_id BETWEEN 13 AND 19
  AND NOT EXISTS (SELECT 1 FROM dbo.Medicine_Master m WHERE m.medicine_type_id = t.medicine_type_id);
