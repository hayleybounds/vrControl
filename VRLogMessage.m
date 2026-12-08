function VRLogMessage(expInfo, message, defer)
% Call this to log any message to the data log files in the central
% directory and the animal directory
%
%   VRLogMessage(expInfo, message)         write immediately (as before)
%   VRLogMessage(expInfo, message, true)   buffer it, write at the next flush
%   VRLogMessage(expInfo)                  blank spacer line
%
% The animal log lives on the server share (expInfo.AnimalDir), so each
% immediate write costs a network round-trip. Calls made from inside the
% frame loop should pass defer=true; the buffered lines are written out by
% VRLogFlush, which trialEnd/experimentEnd/emergencyShutdown call at points
% where a slow write doesn't drop a frame.
%
% The timestamp is taken here, when the event happens, not at flush time.

if nargin < 2
    message = [];
end
if nargin < 3 || isempty(defer)
    defer = false;
end

if ~isempty(message)
    timeStamp = datestr(now, 'dd-mmm-yyyy HH:MM:SS.FFF');
    line = sprintf('%s     %s \n', timeStamp, message);
else
    line = sprintf('%s     %s \n', ' ', ' ');
end

if defer
    VRLogFlush(expInfo, line); % buffer only
else
    VRLogFlush(expInfo, line, true); % buffer then write everything out
end

end
