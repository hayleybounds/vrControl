function stats = measureRewardFrameLag(trialFile, doPlot)
% MEASUREREWARDFRAMELAG Quantify frame-loop stalls around reward delivery.
%
%   stats = measureRewardFrameLag(trialFile)
%
% Works on any saved *_VRBehavior_trial.mat (or a trialInfo struct passed
% directly), including sessions recorded before any lag fix, so you can
% compare before/after.
%
% The measurement: trialInfo.time(trial, flipIdx) is the Psychtoolbox vbl
% recorded immediately after each Screen('Flip') (operateTrial.m:67). The
% reward work (valve arming, console fprintf, log writes, updateWindow
% drawnow) all happens LATER in the same loop iteration, so its cost shows
% up in the interval between flip f and flip f+1, where f is
% trialInfo.rewardDeliveryFrame(trial). Comparing that one interval against
% the session's own baseline interval isolates the reward-frame cost.
%
% Returns a struct with (all times in ms):
%   .baselineMs     median inter-flip interval, reward frames excluded
%   .rewardMs       the interval spanning each reward's loop iteration
%   .excessMs       rewardMs - baselineMs, per reward
%   .medianExcessMs
%   .p90ExcessMs
%   .framesDropped  how many rewards cost >= 1 extra frame period
%   .fracDropped
%   .baselineDropRate  drop rate on non-reward frames, for reference

if nargin < 2 || isempty(doPlot), doPlot = true; end

% ---- load -------------------------------------------------------------
if ischar(trialFile) || isstring(trialFile)
    S = load(char(trialFile), 'trialInfo');
    trialInfo = S.trialInfo;
elseif isstruct(trialFile)
    trialInfo = trialFile;
else
    error('Pass a path to a *_trial.mat file or a trialInfo struct.');
end

t = full(trialInfo.time);
rewFrame = full(trialInfo.rewardDeliveryFrame(:));
nTrials = size(t, 1);

% ---- collect intervals -------------------------------------------------
allIntervals = [];       % every inter-flip interval, for the baseline
isRewardAdjacent = [];   % mask: interval overlaps a reward iteration
rewardMs = [];
rewardTrial = [];

for iTrial = 1:nTrials
    row = t(iTrial, :);
    nFlips = find(row > 0, 1, 'last');
    if isempty(nFlips) || nFlips < 3, continue; end
    tt = row(1:nFlips);
    d = diff(tt) * 1000;  % ms; d(k) spans loop iteration k

    % reward iterations in this trial: the automatic one plus any user ones
    f = [];
    if iTrial <= numel(rewFrame) && rewFrame(iTrial) > 0
        f = rewFrame(iTrial);
    end
    if isfield(trialInfo, 'userRewardFrames') && ...
            iTrial <= numel(trialInfo.userRewardFrames) && ...
            ~isempty(trialInfo.userRewardFrames{iTrial})
        f = [f, trialInfo.userRewardFrames{iTrial}(:)'];  %#ok<AGROW>
    end
    f = f(f >= 1 & f <= numel(d));

    mask = false(size(d));
    mask(f) = true;
    % the frame after a stall often recovers early, so exclude it from the
    % baseline too without counting it as a reward sample
    exclude = mask;
    exclude(min(f + 1, numel(d))) = true;

    allIntervals = [allIntervals, d];            %#ok<AGROW>
    isRewardAdjacent = [isRewardAdjacent, exclude]; %#ok<AGROW>
    rewardMs = [rewardMs, d(f)];                 %#ok<AGROW>
    rewardTrial = [rewardTrial, repmat(iTrial, 1, numel(f))]; %#ok<AGROW>
end

if isempty(rewardMs)
    error('No rewards found in this session.');
end

% ---- stats -------------------------------------------------------------
baseline = median(allIntervals(~isRewardAdjacent));
excess = rewardMs - baseline;

stats.file = trialFile;
stats.nRewards = numel(rewardMs);
stats.baselineMs = baseline;
stats.rewardMs = rewardMs;
stats.rewardTrial = rewardTrial;
stats.excessMs = excess;
stats.medianExcessMs = median(excess);
stats.p90ExcessMs = prctile(excess, 90);
stats.maxExcessMs = max(excess);
stats.framesDropped = sum(rewardMs > 1.5 * baseline);
stats.fracDropped = stats.framesDropped / numel(rewardMs);

nonReward = allIntervals(~isRewardAdjacent);
stats.baselineDropRate = mean(nonReward > 1.5 * baseline);

% ---- report ------------------------------------------------------------
fprintf('\n--- reward-frame lag ---\n');
fprintf('rewards analysed      : %d\n', stats.nRewards);
fprintf('baseline frame period : %.2f ms\n', stats.baselineMs);
fprintf('reward frame, median  : %.2f ms  (excess %+.2f ms)\n', ...
    median(rewardMs), stats.medianExcessMs);
fprintf('reward frame, p90     : %.2f ms  (excess %+.2f ms)\n', ...
    prctile(rewardMs, 90), stats.p90ExcessMs);
fprintf('reward frame, worst   : %.2f ms  (excess %+.2f ms)\n', ...
    max(rewardMs), stats.maxExcessMs);
fprintf('rewards dropping >=1 frame : %d / %d  (%.1f%%)\n', ...
    stats.framesDropped, stats.nRewards, 100 * stats.fracDropped);
fprintf('same metric on normal frames: %.2f%%  <-- compare\n', ...
    100 * stats.baselineDropRate);

if doPlot
    figure('Name', 'reward frame lag', 'Color', 'w');
    subplot(1, 2, 1);
    edges = linspace(0, max([max(allIntervals), 2 * baseline]), 60);
    histogram(nonReward, edges, 'Normalization', 'probability', ...
        'DisplayName', 'normal frames'); hold on;
    histogram(rewardMs, edges, 'Normalization', 'probability', ...
        'DisplayName', 'reward frames');
    xline(baseline, 'k--', 'baseline');
    xlabel('inter-flip interval (ms)'); ylabel('fraction');
    legend('Location', 'best'); box off;

    subplot(1, 2, 2);
    plot(rewardTrial, excess, 'o'); hold on;
    yline(0, 'k--');
    xlabel('trial'); ylabel('excess over baseline (ms)');
    title(sprintf('median %+.1f ms', stats.medianExcessMs)); box off;
end

end
