-- Pure view state for the temporary independent option selector.
-- No gameplay callback, global selection or saved state is used.
local M={}
function M.current(context)
    local rows=context.choiceRows or {}
    for i,row in ipairs(rows) do
        if row.guid==context.choiceGUID then return row,i end
    end
    return rows[1],1
end
function M.setRows(context,rows)
    context.choiceRows=rows or {}
    local row=M.current(context)
    context.choiceGUID=row and row.guid or false
end
function M.label(context)
    local row,index=M.current(context)
    if not row then return "No resource choices" end
    local label="Choose"
    for _,option in ipairs(row.options) do
        if option.key==row.selected then label=option.label break end
    end
    return tostring(index).."/"..#context.choiceRows.." "..row.name..": "..label
end
function M.click(context,button,valid)
    if not context.expanded or not context.choiceControls then return false end
    local row,index=M.current(context)
    if not row then return false end
    if button=="-2" then
        local nextRow=context.choiceRows[index%#context.choiceRows+1]
        context.choiceGUID=nextRow.guid
        return "navigate"
    end
    if button~="-1" or not valid(row) then return false end
    local current=0
    for i,option in ipairs(row.options) do
        if option.key==row.selected then current=i break end
    end
    local option=row.options[current%#row.options+1]
    local selected=context.selections[row.guid] or {}
    if row.sideways then selected.sideways=option.key else selected.effect=option.key end
    context.selections[row.guid]=selected
    return "changed"
end
return M
