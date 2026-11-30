-- Small shared helpers for standalone Lua 5.2 regression scripts.
local M={}

function M.read(path)
    local file=assert(io.open(path,"r"))
    local content=file:read("*a")
    file:close()
    return content
end

function M.section(source,first,last)
    local a=assert(source:find(first,1,true),"Missing start: "..first)
    local b=assert(source:find(last,a+#first,true),"Missing end: "..last)
    return source:sub(a,b-1)
end

function M.eq(actual,expected,message)
    assert(actual==expected,(message or "Mismatch")..": expected "..tostring(expected)..", got "..tostring(actual))
end

return M
