-- CSAT Callback Script (Triggered on Hangup)
-- Supports Idempotency, Retry Logic, Internal/External Routing, and Synchronous Connection Check

local api = freeswitch.API()

-- Mode A: If triggered directly from api_hangup_hook (no argv passed yet),
-- extract variables using your exact working headers and spawn async worker so the phone frees up
if not argv[1] then
    local caller = (session and session:getVariable("caller_id_number")) or (env and env:getHeader("Caller-Caller-ID-Number")) or "Unknown"
    local destination = (session and session:getVariable("destination_number")) or (env and env:getHeader("Caller-Destination-Number")) or "Unknown"
    local answer_stamp = (session and session:getVariable("real_answered_at")) or (session and session:getVariable("answer_stamp")) or (env and env:getHeader("variable_answer_stamp")) or "N/A"
    local call_uuid = (session and session:getVariable("uuid")) or (env and env:getHeader("Unique-ID")) or (env and env:getHeader("variable_uuid")) or "Unknown"

    -- Ensure original call was answered and is not the 9999 survey extension itself
    if answer_stamp ~= "N/A" and answer_stamp ~= "" and caller ~= "Unknown" and destination ~= "9999" and caller ~= "9999" then
        api:executeString(string.format("luarun csat_callback.lua %s %s %s", caller, destination, call_uuid))
    end
    return
end

-- Mode B: Worker execution (runs after original call has completely hung up)
local caller = argv[1]
local destination = argv[2]
local call_uuid = argv[3]

-- 1. Error Handling: Validate inputs
if not caller or caller == "Unknown" or destination == "9999" or caller == "9999" then
    freeswitch.consoleLog("WARNING", "[CSAT] Invalid caller or survey leg. Aborting.\n")
    return
end

-- 2. Idempotency: Prevent duplicate callbacks for the same call_uuid
local lock_file = "/tmp/csat_lock_" .. tostring(call_uuid)
local f_check = io.open(lock_file, "r")
if f_check then
    f_check:close()
    freeswitch.consoleLog("NOTICE", "[CSAT] Idempotency check: Call " .. tostring(call_uuid) .. " already processed.\n")
    return
end

local f_lock = io.open(lock_file, "w")
if f_lock then
    f_lock:write("PROCESSED\n")
    f_lock:close()
end

-- 3. Routing Logic: Internal user vs External number
local dial_target = ""
if string.match(caller, "^10%d%d$") then
    dial_target = "user/" .. caller
else
    dial_target = "sofia/gateway/external/" .. caller
end

-- Wait 2 seconds for softphone to finish hangup
freeswitch.msleep(2000)

-- 4. Retry Loop & Synchronous Connection Check (No bgapi originate)
local max_retries = 3
local retry_delay_ms = 5000
local attempt = 0
local connected = false

local originate_str = string.format(
    "{ignore_early_media=true,absolute_codec_string=PCMA,PCMU,origination_caller_id_name='CSAT',origination_caller_id_number=9999,originate_timeout=20,original_call_uuid=%s}%s",
    call_uuid, dial_target
)

while attempt < max_retries and not connected do
    attempt = attempt + 1
    freeswitch.consoleLog("INFO", string.format("[CSAT] Calling %s (Attempt %d/%d)...\n", dial_target, attempt, max_retries))

    -- Create session synchronously; only returns ready() when user actually answers
    local cb_session = freeswitch.Session(originate_str)

    if cb_session:ready() then
        connected = true
        freeswitch.consoleLog("INFO", "[CSAT] Call connected to " .. caller .. " on attempt " .. attempt .. "\n")
        
        -- Transfer answered call to extension 9999 in default xml dialplan
        cb_session:transfer("9999", "XML", "default")
    else
        local cause = cb_session:hangupCause() or "UNKNOWN"
        freeswitch.consoleLog("WARNING", string.format("[CSAT] Attempt %d failed. Cause: %s\n", attempt, cause))

        -- Stop retrying if user explicitly rejected the call
        if cause == "CALL_REJECTED" or cause == "UNALLOCATED_NUMBER" then
            freeswitch.consoleLog("NOTICE", "[CSAT] Call rejected by user. Stopping retries.\n")
            break
        end

        if attempt < max_retries then
            freeswitch.msleep(retry_delay_ms)
        end
    end
end

if not connected then
    freeswitch.consoleLog("ERR", "[CSAT] Callback failed after " .. max_retries .. " attempts for caller " .. caller .. "\n")
end
