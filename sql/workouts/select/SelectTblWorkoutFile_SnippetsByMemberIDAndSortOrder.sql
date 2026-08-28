select SnippetGUID, SortOrder
from tblWorkoutFile
where memberID = :MemberID and sortOrder >= :sortOrder and SnippetGUID != :excludeGUID and WorkoutFileID = -1
order by sortOrder