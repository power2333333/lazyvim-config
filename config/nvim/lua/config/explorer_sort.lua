local M = {}

-- Compare digit runs as integers without losing precision on long numbers.
-- Keep the existing case-sensitive ordering for all other characters.
function M.less(a, b)
  local ai, bi = 1, 1
  while ai <= #a and bi <= #b do
    local ac, bc = a:byte(ai), b:byte(bi)
    if ac >= 48 and ac <= 57 and bc >= 48 and bc <= 57 then
      local ae = a:find("[^0-9]", ai) or (#a + 1)
      local be = b:find("[^0-9]", bi) or (#b + 1)
      local an = a:sub(ai, ae - 1):gsub("^0+", "")
      local bn = b:sub(bi, be - 1):gsub("^0+", "")
      if #an ~= #bn then
        return #an < #bn
      end
      if an ~= bn then
        return an < bn
      end
      if ae - ai ~= be - bi then
        return ae - ai < be - bi
      end
      ai, bi = ae, be
    else
      if ac ~= bc then
        return ac < bc
      end
      ai, bi = ai + 1, bi + 1
    end
  end
  return ai > #a and bi <= #b
end

-- This installed Snacks version has no configurable tree name comparator.
-- Adapt only its traversal; sorting before callbacks keeps tree connectors,
-- directory grouping, filtering and recursive navigation in the same order.
local function walk(self, node, fn, opts)
  local abort = fn(node)
  if abort ~= nil then
    return abort
  end
  local children = vim.tbl_values(node.children)
  table.sort(children, function(a, b)
    if a.dir ~= b.dir then
      return a.dir
    end
    return M.less(a.name, b.name)
  end)
  for index, child in ipairs(children) do
    child.last = index == #children
    if child.dir and (child.open or (opts and opts.all)) then
      abort = self:walk(child, fn, opts)
    else
      abort = fn(child)
    end
    if abort then
      return true
    end
  end
  return false
end

function M.setup()
  require("snacks.explorer.tree").walk = walk
end

return M
