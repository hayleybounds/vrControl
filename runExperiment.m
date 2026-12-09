function runExperiment(expSettings)
% runExperiment takes in a settings structure (which is the output
% of the vrControlGUI)
% 
% -- ATL -- runExperiment performs a blenderVR mouse experience  
% -- ATL -- Note that many evalc commands are used to minimize the output
% to the workspace from PsychToolbox, which I find annoying and distracting
% from what's relevant.
% 
% -- ATL -- In Progress / Needs Updates:
% Currently working on updating the giveReward code, it catches some frames
% when reward is given... why? 

%% -- vrControl uses four structures that are continuously passed through --
% 1. rigInfo: this contains rig information that doesn't change much
% 2. expInfo: this contains experiment settings, including trial type data
% 3. hwInfo: this contains hwInformation like the rotary/lick encoders
% 4. runInfo: this is continuously updated throughout each trial 
% 5. trialInfo: this is a struct that stores data collected each trial
%% 0 - added by hayley 19/05/2026. move to directory of this code
mfile_name          = mfilename('fullpath');
[pathstr,name,ext]  = fileparts(mfile_name);
cd(pathstr);
%% 1. Retrieve rigInfo (hard coded parameters in rigParameters() function)

rigInfo = rigParameters(); 
rigInfo.wheelCircumference = 2*pi*rigInfo.wheelRadius;

% define the UDP port
rigInfo = rigInfo.initialiseUDPports(rigInfo);

%% 2. Handle expInfo (trial parameters and experimental settings & info)

expInfo.trainingMode = expSettings.useTrainingMode;
expInfo.animalName = expSettings.animalName;
expInfo.sessionName = expSettings.sessionOffset + 1; 
expInfo.dateStr = datestr(now, 'yyyymmdd');
while true
    % While loop ensures that the sessionName is novel
    expInfo.expRef = dat.constructExpRef(expInfo.animalName,now,expInfo.sessionName);
    expInfo.LocalDir = dat.expPath(expInfo.expRef, 'local', 'master');
    if exist(expInfo.LocalDir,'dir')
        expInfo.sessionName = expInfo.sessionName + 1; % try again
    else
        fprintf('Animal: %s --- Session Number: %d\n',expInfo.animalName, expInfo.sessionName);
        expInfo.sessionName = num2str(expInfo.sessionName);
        break
    end
end

% Create Directories (ATL: a lot of these are unnecessary...)
expInfo.ServerDir = dat.expPath(expInfo.expRef, 'main', 'master');
expInfo.AnimalDir = fullfile(expInfo.ServerDir, expInfo.animalName);
if ~isfolder(expInfo.AnimalDir), mkdir(expInfo.AnimalDir); end
if ~isfolder(expInfo.LocalDir), mkdir(expInfo.LocalDir); end
expInfo.SESSION_NAME = fullfile(expInfo.LocalDir, [expInfo.expRef, '_VRBehavior']);
expInfo.centralLogName = fullfile(rigInfo.dirSave, 'centralLog');
expInfo.animalLogName  = [expInfo.AnimalDir filesep expInfo.animalName '_log'];
expInfo.useUpdateWindow = true;

trialStructure = createTrialStructure(expSettings); % convert expSettings to trialStructure

% Copy trial data from trial structure to expInfo
fields2copy = {'maxTrials','maxDuration','preventBackwardMovement','envIndex','roomLength','rewardPosition',...
    'rewardTolerance','intertrialInterval','probReward','activeLick','activeStop','mvmtGain','startPosition','getEnvName','envNames','envPaths'};
for f = 1:length(fields2copy), expInfo.(fields2copy{f}) = trialStructure.(fields2copy{f}); end

expInfo.lickEncoder = rigInfo.lickEncoderAvailable && ...
    any(expInfo.activeLick); % use for dynamically engaging with the lick encoder hardware
expInfo.rewardSize = expSettings.rewardSize;

%% 3. Prepare hwInfo structure

intializePsychToolboxString = 'Screen(''Preference'',''VisualDebugLevel'', 0)';
evalc(intializePsychToolboxString);
Screen('Preference', 'SkipSyncTests', 1);

% Prepare Screen
thisScreen = rigInfo.screenNumber;
hwInfo.screenInfo = prepareScreenVR(thisScreen,rigInfo);

% define synchronization square read by photodiode
if strcmp(rigInfo.photodiodePos,'right')
    hwInfo.photodiodeRect = struct('rect',[(hwInfo.screenInfo.Xmax - rigInfo.photodiodeSize(1)) 0 ...
        hwInfo.screenInfo.Xmax      rigInfo.photodiodeSize(2) - 1], ...
        'colorOn', [1 1 1], 'colorOff', [0 0 0]);
elseif strcmp(rigInfo.photodiodePos,'left')
    hwInfo.photodiodeRect = struct('rect',[0 0 rigInfo.photodiodeSize(1)-1  ...
        rigInfo.photodiodeSize(2)-1], ...
        'colorOn', [1 1 1], 'colorOff', [0 0 0]);
elseif strcmp(rigInfo.photodiodePos,'centerBottomRight')
    % bottom-right corner of the middle third (centre monitor of a 3-screen span)
    xR = round(2*hwInfo.screenInfo.Xmax/3);
    yB = hwInfo.screenInfo.Ymax;
    hwInfo.photodiodeRect = struct('rect',[xR - rigInfo.photodiodeSize(1), ...
        yB - rigInfo.photodiodeSize(2), xR, yB], ...
        'colorOn', [1 1 1], 'colorOff', [0 0 0]);
else
    error('Unknown rigInfo.photodiodePos: %s', rigInfo.photodiodePos);
end

if ~rigInfo.useKeyboard
    hwInfo.BALLPort = 9999;
    % Setup wheel hardware info
    hwInfo.session = daq.createSession('ni');
    hwInfo.session.Rate = rigInfo.NIsessRate;
    hwInfo.rotEnc = hw.DaqRotaryEncoder;
    hwInfo.rotEnc.DaqSession = hwInfo.session;
    hwInfo.rotEnc.DaqId = rigInfo.NIdevID;
    hwInfo.rotEnc.DaqChannelId = rigInfo.NIRotEnc;
    hwInfo.rotEnc.createDaqChannel;
    hwInfo.rotEnc.zero();
    
    if expInfo.lickEncoder && ~isempty(rigInfo.NILicEnc)
        % Then we need to add a lick encoder
        hwInfo.likEnc = hw.DaqLickEncoder;
        hwInfo.likEnc.DaqSession = hwInfo.session;
        hwInfo.likEnc.DaqId = rigInfo.NIdevID;
        hwInfo.likEnc.DaqChannelId = rigInfo.NILicEnc;
        hwInfo.likEnc = hwInfo.likEnc.createDaqChannel;
    end
    
    hwInfo.sessionVal = daq.createSession('ni');
    hwInfo.sessionVal.Rate = rigInfo.NIsessRate;
    
    if rigInfo.useAnalogRewardValve
        hwInfo.rewVal = hw.DaqRewardValve_Analog;
    else
        hwInfo.rewVal = hw.DaqRewardValve;
    end
    load(rigInfo.WaterCalibrationFile);
    hwInfo.rewVal.DaqSession = hwInfo.sessionVal;
    hwInfo.rewVal.DaqId = rigInfo.NIdevID;
    hwInfo.rewVal.DaqChannelId = rigInfo.NIRewVal;
    hwInfo.rewVal.createDaqChannel;
    hwInfo.rewVal.MeasuredDeliveries = Water_calibs(end).measuredDeliveries;
    hwInfo.rewVal.OpenValue = 10;
    hwInfo.rewVal.ClosedValue = 0;
    
    if rigInfo.useAnalogRewardValve
        hwInfo.rewVal.close;
    else
        if rigInfo.rewardSizeByVolume
            hwInfo.rewVal.prepareRewardDelivery(expInfo.rewardSize, 'ul');
        else
            hwInfo.rewVal.prepareRewardDelivery(rigInfo.PASSvalveTime, 's');
        end
        hwInfo.rewVal.prepareDigitalTrigger()
    end

else
    % setup keyboard situation
    KbName('UnifyKeyNames');
    hwInfo.moveForward = KbName('UpArrow');
    hwInfo.moveBackward = KbName('DownArrow');
    hwInfo.increaseSpeed = KbName('RightArrow');
    hwInfo.decreaseSpeed = KbName('LeftArrow');
    hwInfo.minKeyboardSpeed = 1; % cm
    hwInfo.maxKeyboardSpeed = 9; % cm
    hwInfo.stepKeyboardSpeed = 1; % cm
    hwInfo.keyboardSpeed = 3; % cm
end


%% 4. Prepare runInfo structure

runInfo = [];
runInfo.rewardStartT = timer('TimerFcn', 'reward(0.0)');
runInfo.STOPrewardStopT= timer('TimerFcn', 'reward(1.0)','StartDelay', 0);
runInfo.BASErewardStopT= timer('TimerFcn', 'reward(1.0)','StartDelay', rigInfo.waterValveTime );
runInfo.currTrial = 0;
runInfo.flipIdx = 0; % Counts flips throughout trial to store data in trialInfo
runInfo.roomPosition = rigInfo.minimumPosition; % current position
runInfo.move2NextTrial = 0;
runInfo.rewardAvailable = 1; % FLAG to determine if reward has been delivered on current trial (set to 0 if delivered)
runInfo.abort = 0; % turns to 1 if user aborts using the escape key
runInfo.inRewardZone = false;
runInfo.rewZoneTimerActive = false;
runInfo.timeInRewardZone = [];
runInfo.vrEnvIdx = [];
runInfo.pdLevel = 0; % always start at 0 because we have a ramp up from 0 indicating the ITI!
runInfo.totalValveOpenTime = 0; % for tracking duration of reward delivery
runInfo.trialStartTime = []; % timer for tracking duration of trial
runInfo.trainingTimer = tic;

% Load VR Environment File(s)
numOptions = length(expSettings.vrOptions);
idxInUse = unique(trialStructure.envIndex);
runInfo.vrEnvs = cell(1,numOptions);
% Read from the local mirror of the server folder (sync is ~1s when nothing changed)
vrLocalDirectory = syncVrDirectory(expSettings.vrDirectory);
fprintf(1, '#ATL: Loading environments from: %s (local copy: %s)\n', expSettings.vrDirectory, vrLocalDirectory);
for vrOpt = 1:numOptions
    if ~ismember(vrOpt, idxInUse), continue, end % only load environments that are in use
    cpath = fullfile(vrLocalDirectory, sprintf('%s%s', trialStructure.getEnvName(vrOpt), expSettings.vrExtension));
    vrTifInfo = imfinfo(cpath);
    height = vrTifInfo(1).Height;
    width = vrTifInfo(1).Width;
    if length(vrTifInfo) ~= expSettings.vrFrames(vrOpt)
        error('Handshake between expSettings and trialStructure did not work out (or some earlier issue with the GUI occurred).');
    end
    numVrFrames = expSettings.vrFramesDS(vrOpt);
    fprintf(1, '#ATL: Loading %s, downsampling from %i frames to %i frames (dsratio:%i)...\n',...
        trialStructure.getEnvName(vrOpt), expSettings.vrFrames(vrOpt), expSettings.vrFramesDS(vrOpt), expSettings.vrDSFactor(vrOpt));
    runInfo.vrEnvs{vrOpt} = zeros(height,width,3,numVrFrames,'uint8');
    % Open the tif once and step through frames (imread(path,idx) reopens and
    % re-seeks the file for every frame, ~2.5x slower from the server)
    warnState = warning('off','imageio:tiffutils:libtiffWarning'); % unknown-tag warnings
    tifObj = Tiff(cpath,'r'); % starts at frame 1
    for f = 1:numVrFrames
        runInfo.vrEnvs{vrOpt}(:,:,:,f) = uint8(tifObj.read());
        if f < numVrFrames
            % step forward sequentially (setDirectory re-scans from the start each call)
            for k = 1:expSettings.vrDSFactor(vrOpt), tifObj.nextDirectory(); end
        end
    end
    tifObj.close();
    warning(warnState);
end


%% 5. Prepare trialInfo structure

% We need to preallocate arrays for storing trial info from each vr frame
% There's an estimated maximum number of frames per trial based on the
% preferred refresh rate and the maximum trial duration
% This overAllocate factor overestimates that to make sure no failure
% occurs during the experiment
overAllocate = 1.1 * (2*rigInfo.PrefRefreshRate) * expSettings.maxTrialDuration; 

% Preallocate arrays for tracking data related to each trial
trialInfo.trialIdx = sparse(zeros(expSettings.maxTrialNumber,1)); % trial idx (should count up)
trialInfo.startTime = sparse(zeros(expSettings.maxTrialNumber,1)); % timestamp of trial start
trialInfo.startPosition = sparse(zeros(expSettings.maxTrialNumber,1)); % initial position within virtual environment
trialInfo.activeLicking = sparse(zeros(expSettings.maxTrialNumber,1)); % copy here for easy saving
trialInfo.activeStopping = sparse(zeros(expSettings.maxTrialNumber,1)); % copy here for easy saving
trialInfo.rewardPosition = sparse(zeros(expSettings.maxTrialNumber,1)); % copy here for easy saving
trialInfo.rewardTolerance = sparse(zeros(expSettings.maxTrialNumber,1)); % copy here for easy saving
trialInfo.vrEnvIdx = sparse(zeros(expSettings.maxTrialNumber,1)); % copy here for easy saving
trialInfo.iti = sparse(zeros(expSettings.maxTrialNumber,1)); % duration of true ITI (always greater than minimum requested)
trialInfo.outcome = sparse(zeros(expSettings.maxTrialNumber,1)); % was a reward delivered
trialInfo.rewardDeliveryFrame = sparse(zeros(expSettings.maxTrialNumber,1)); % the "count"(flip idx) in which reward delivered
trialInfo.rewardAvailable = sparse(zeros(expSettings.maxTrialNumber,1)); % boolean if reward was available on trial 
trialInfo.userRewardNumber = sparse(zeros(expSettings.maxTrialNumber,1)); % the number of user rewards given (using spacebar)
trialInfo.userRewardFrames = cell(expSettings.maxTrialNumber,1); % the frame idx during user reward delivery

% Preallocate arrays for tracking data related to each frame
trialInfo.time = sparse(zeros(expSettings.maxTrialNumber, overAllocate,'double'));
trialInfo.lick = sparse(zeros(expSettings.maxTrialNumber, overAllocate,'double'));
trialInfo.stop = sparse(zeros(expSettings.maxTrialNumber, overAllocate,'double')); 
trialInfo.inRewardZone = sparse(zeros(expSettings.maxTrialNumber, overAllocate,'double')); 
trialInfo.roomPosition = sparse(zeros(expSettings.maxTrialNumber, overAllocate,'double')); % position in corridor
trialInfo.frameIdx = sparse(zeros(expSettings.maxTrialNumber, overAllocate,'double')); % which frame is on
trialInfo.pdLevel = sparse(zeros(expSettings.maxTrialNumber, overAllocate,'double')); % whether the photodiode is up or down


%% 6. Open vrUpdateWindow

if expInfo.trainingMode
    expInfo.useUpdateWindow = true;
    updateWindow = vrControlTrainingWindow();
    updateWindow.setAvailableEnvironments(unique(expInfo.envIndex), expInfo.getEnvName);
    updateWindow.setCurrentTrial(1);
    updateWindow.envIdx.Value = expInfo.envIndex(1);
    updateWindow.minimumITI.Value = expInfo.intertrialInterval(1);
    updateWindow.maxTrialDuration.Value = expInfo.maxDuration;
    updateWindow.envLength.Value = expInfo.roomLength(1);
    updateWindow.mvmtGain.Value = expInfo.mvmtGain(1);
    updateWindow.rewardPosition.Value = expInfo.rewardPosition(1);
    updateWindow.rewardTolerance.Value = expInfo.rewardTolerance(1);
    updateWindow.probReward.Value = expInfo.probReward(1);
    updateWindow.lickRequired.Value = expInfo.activeLick(1);
    updateWindow.stopRequired.Value = logical(expInfo.activeStop(1));
    updateWindow.stopDuration.Value = expInfo.activeStop(1);
else
    if expInfo.useUpdateWindow
        updateWindow = vrControlUpdateWindow(); 
    end
end


%% -- now, prepare vrcontrol loop --

fprintf('\nStarting MouseBall session %s\n', datestr(now, 'mm-dd'));
GetSecs; %To get it started once

VRLogMessage(expInfo);
VRmessage = ['Starting new experiment with animal ' expInfo.animalName ':'];
VRLogMessage(expInfo, VRmessage);
VRLogMessage(expInfo);


VRmessage = ['ExpStart ' expInfo.animalName ' ' expInfo.dateStr ' ' expInfo.sessionName];
rigInfo = rigInfo.sendUDPmessage(rigInfo, VRmessage);
VRLogMessage(expInfo, VRmessage);
if expInfo.useUpdateWindow
    disp('Press yellow start button to continue after confirming Timeline has started...')
    updateWindow.enableStart();
    waitfor(updateWindow, 'timelineActive', true);
else
    disp('Press key to continue after confirming Timeline has started...')
    pause()
end

runInfo.ititimer = tic; % Initialize this here (usually reset in operateTrial)
fhandle = @prepareTrial;
try
    while ~isempty(fhandle)
        % main loop, active during experiment
        [fhandle, runInfo, trialInfo, expInfo] = feval(fhandle, rigInfo, hwInfo, expInfo, runInfo, trialInfo, updateWindow);
    end
catch ME
    % Any error during the experiment: save what we have, shut down hardware &
    % screen, tell other rig PCs the experiment ended, then rethrow the error
    emergencyShutdown(ME, rigInfo, hwInfo, expInfo, runInfo, trialInfo);
    rethrow(ME);
end

fprintf(['TotalValveOpen = ' num2str(runInfo.totalValveOpenTime) ' ul\n']);
close all;
end


function emergencyShutdown(ME, rigInfo, hwInfo, expInfo, runInfo, trialInfo)
% Each step is wrapped separately so that one failure doesn't prevent the rest
fprintf(2, '\n#### vrControl crashed during trial %d: %s\n', runInfo.currTrial, ME.message);
fprintf(2, '#### Saving data and shutting down...\n');

% Give keyboard back to MATLAB first, so the command window is usable
try ListenChar(0); catch, end
try Priority(0); catch, end

% Save data (same file trialEnd writes, plus the error). trialInfo contains
% everything up to the start of the trial in which the error occurred.
try
    crashError = ME; %#ok<NASGU>
    save(sprintf('%s_trial', expInfo.SESSION_NAME), 'trialInfo', 'expInfo', 'rigInfo', 'crashError');
    fprintf(2, '#### Data saved to %s_trial.mat\n', expInfo.SESSION_NAME);
catch saveErr
    fprintf(2, '#### FAILED to save data: %s\n', saveErr.message);
end

% Log and notify other rig PCs (timeline, cameras) that the experiment ended
try
    VRmessage = sprintf('CRASH for animal %s, on date %s, session %s, trialNum %d: %s', ...
        expInfo.animalName, expInfo.dateStr, expInfo.sessionName, runInfo.currTrial, ME.message);
    VRLogMessage(expInfo, VRmessage);
    VRLogFlush(expInfo); % make sure nothing buffered is lost
catch, end
try
    rigInfo.sendUDPmessage(rigInfo, ['ExpEnd ' expInfo.animalName ' ' expInfo.dateStr ' ' expInfo.sessionName]);
catch, end
try rigInfo.closeUDPports(rigInfo); catch, end
try pnet('closeall'); catch, end

% Make sure the reward valve is closed
try
    if isfield(hwInfo, 'rewVal') && rigInfo.useAnalogRewardValve
        hwInfo.rewVal.close;
    end
catch, end

try Screen('CloseAll'); catch, end

% Copy data to server
try
    copyfile(expInfo.LocalDir, expInfo.ServerDir);
    fprintf(2, '#### Data copied to %s\n', expInfo.ServerDir);
catch copyErr
    fprintf(2, '#### FAILED to copy data to server: %s\n', copyErr.message);
end
end
