% --- replicate runExperiment's screen setup ---
%rigInfo = rigParameters();
%rigInfo.doScreenTransform = false;
%rigInfo.doScreenFlip      = false;
rigInfo = VRRigInfo;
expInfo.OFFLINE=false;
evalc('Screen(''Preference'',''VisualDebugLevel'', 0)');
Screen('Preference', 'SkipSyncTests', 1);

thisScreen = rigInfo.screenNumber;
%screenInfo = prepareScreenVR(thisScreen, rigInfo);
myscreen = prepareScreen(2,rigInfo,expInfo);
q
win = screenInfo.windowPtr;          % <-- here's your windowPtr

fprintf('screenRect: %s\n', mat2str(screenInfo.screenRect));
disp(Screen('GetWindowInfo', win));

% --- checkerboard test ---
n = 64;
test = uint8(255 * (checkerboard(n, 1024/(2*n), 3840/(2*n)) > 0.5));
test = repmat(test, 1, 1, 3);

tex = Screen('MakeTexture', win, test);
Screen('DrawTexture', win, tex, [], screenInfo.screenRect, 0);

pre = Screen('GetImage', win, [], 'drawBuffer');
Screen('Flip', win);
post = Screen('GetImage', win, [], 'backBuffer');

%imwrite(pre(:,:,1:3),  'capture_pre_warp.png');
%imwrite(post(:,:,1:3), 'capture_post_warp.png');
fprintf('pre: %dx%d, post: %dx%d\n', size(pre,2), size(pre,1), size(post,2), size(post,1));

KbWait;              % look at the screen, press any key
Screen('CloseAll');