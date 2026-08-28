delete from tblWorkoutfile
where lastupdateticks <> "" and ( memberid = :MemberID or memberid = 1) and IsDirty = 0