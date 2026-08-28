CREATE TRIGGER IF NOT EXISTS DeleteWorkoutData 
	BEFORE
	DELETE
	ON 'tblworkoutsummary'
	FOR EACH ROW
	BEGIN
	delete from tblworkoutdata where WorkoutSummaryID = OLD.WorkoutSummaryID;
	END;