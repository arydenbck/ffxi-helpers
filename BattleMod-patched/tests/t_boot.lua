package.path = '/home/claude/bm/tests/?.lua;'..package.path
local H = require('harness')
for _,v in ipairs{'orig','patched'} do
    local env = H.boot('/home/claude/bm/'..v)
    print(v, 'booted; listener', env.action_listener ~= nil, 'filter.enemies', env.filter and env.filter.enemies ~= nil,
          'T_new at load', env.__stats.T_new, 'common_nouns', type(env.common_nouns))
end
