-- Set the hangup hook to process CDR summary
session:setVariable("api_on_hangup", "lua log_task_summary.lua")

-- Initialize basic call outcome variables
session:setVariable("ai_resolved", "true")
session:setVariable("transferred_to_human", "false")
session:setVariable("transfer_reason", "none")
session:setVariable("csat_collected", "false")

-- Answer the incoming call
session:answer()

-- Capture the actual answer time for SLA tracking
local answer_time = freeswitch.get_time()
session:setVariable("real_answered_at", tostring(answer_time))

-- Simulate human agent transfer logic if needed
local transfer_needed = false
if transfer_needed then
    session:setVariable("ai_resolved", "false")
    session:setVariable("transferred_to_human", "true")
    session:setVariable("transfer_reason", "customer_requested_agent")
    
    -- Bridge the call to an extension or agent
    session:execute("bridge", "user/1000")
end

-- Collect CSAT input with a default system sound file
if session:ready() then
    local min_digits = 1
    local max_digits = 1
    local max_tries = 1
    local timeout = 5000
    local terminators = "#"
    local prompt = "ivr/ivr-please_enter_extension_number.wav"
    local bad_input = "silence_stream://500"
    local var_name = "csat_score"
    local digits_regex = "[1-5]"

    local digits = session:playAndGetDigits(min_digits, max_digits, max_tries, timeout, terminators, prompt, bad_input, var_name, digits_regex)

    if digits ~= "" then
        session:setVariable("csat_score", digits)
        session:setVariable("csat_collected", "true")
    else
        session:setVariable("csat_collected", "false")
    end
end
