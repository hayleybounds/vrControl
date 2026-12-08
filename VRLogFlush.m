function VRLogFlush(expInfo, newLine, doWrite)
% Buffer and write the VR log lines.
%
%   VRLogFlush(expInfo)                  write any buffered lines out now
%   VRLogFlush(expInfo, line)            add a line to the buffer, don't write
%   VRLogFlush(expInfo, line, true)      add a line and write everything out
%
% Called by VRLogMessage; call it directly (with one argument) to flush at a
% safe point - trialEnd, experimentEnd, emergencyShutdown. Lines keep the
% timestamp they were created with, so deferring does not distort the log.
%
% Writing is never allowed to kill a session: a failed write leaves the
% lines in the buffer so the next flush can retry, and warns once.

persistent buffer
if isempty(buffer)
    buffer = {};
end

if nargin >= 2 && ~isempty(newLine)
    buffer{end+1} = newLine;
end
if nargin < 3 || isempty(doWrite)
    doWrite = (nargin < 2); % VRLogFlush(expInfo) means "write now"
end

if ~doWrite || isempty(buffer)
    return;
end

animalLog  = -1;
centralLog = -1;
try
    animalLog  = fopen(expInfo.animalLogName, 'a');
    centralLog = fopen(expInfo.centralLogName, 'a');
    if animalLog < 0 || centralLog < 0
        error('vrControl:logOpenFailed', 'Could not open one of the log files.');
    end
    for iLine = 1:numel(buffer)
        fprintf(animalLog,  '%s', buffer{iLine});
        fprintf(centralLog, '%s', buffer{iLine});
    end
    buffer = {}; % only clear once the writes have gone through
catch ME
    % Keep the lines buffered and try again at the next flush
    warning('vrControl:logWriteFailed', ...
        'Could not write VR log (%d lines still buffered): %s', ...
        numel(buffer), ME.message);
end

if animalLog  > 0, fclose(animalLog);  end
if centralLog > 0, fclose(centralLog); end

end
