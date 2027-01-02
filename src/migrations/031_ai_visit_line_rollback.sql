-- Rollback of 031_ai_visit_line.
IF OBJECT_ID('dbo.ai_visit_line', 'U') IS NOT NULL
    DROP TABLE dbo.ai_visit_line;
GO
