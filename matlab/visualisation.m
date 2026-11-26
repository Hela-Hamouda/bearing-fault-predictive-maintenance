clear; clc; close all;

%% 1. Chargement du fichier
chemin_fichier = 'C:\Users\DELL\Downloads\RollingElementBearingFaultDiagnosis-Data-master\train_data\OuterRaceFault_2.mat';
S = load(chemin_fichier);
champs = fieldnames(S);
donnees = S.(champs{1});
[~, nom_sans_ext] = fileparts(chemin_fichier);

%%CALCUL DU NOMBRE DE FENETRES 
x  = donnees.gs;
fs = donnees.sr;      
Ts = length(x)/fs;    

windowDuration = 0.1;      
overlapRatio   = 0.5;      

windowSize = floor(windowDuration * fs);              
stepSize   = floor(windowSize * (1 - overlapRatio));  
numWindows = floor((length(x) - windowSize) / stepSize) + 1;

fprintf('Fichier : %s\n', nom_sans_ext);
fprintf('Ts = %.3f s | fs = %.0f Hz | N = %d échantillons\n', Ts, fs, length(x));
fprintf('Fenêtre = %.2f s (%d échantillons) | Overlap 50%% -> pas = %d échantillons\n', ...
    windowDuration, windowSize, stepSize);
fprintf('Nombre de fenêtres = %d\n\n', numWindows);

%% 2. Chargement des données Inner Race Fault
dataInner = load(fullfile(matlabroot, 'toolbox', 'predmaint', ...
    'predmaintdemos', 'bearingFaultDiagnosis', ...
    'train_data', 'InnerRaceFault_vload_1.mat'));

xInner = dataInner.bearing.gs;
fsInner = dataInner.bearing.sr;
tInner = (0:length(xInner)-1)/fsInner;

%% xlim
periodeMin = 0;     
periodeMax = 0.1;    

%%  kurtosis sur une portion 
function kurtZoom = kurtosisSurPeriode(x, fs, tMin, tMax)
    idxStart = max(1, round(tMin*fs)+1);
    idxEnd   = min(length(x), round(tMax*fs));
    segmentTotal = x(idxStart:idxEnd);
    kurtZoom = kurtosis(segmentTotal);
end

%% 3. Signal brut dans le temps
kurtInnerZoom = kurtosisSurPeriode(xInner, fsInner, periodeMin, periodeMax);

figure
plot(tInner, xInner)
xlabel('Time, (s)')
ylabel('Acceleration (g)')
title(['Raw Signal: Inner Race Fault, kurtosis [' num2str(periodeMin) '-' num2str(periodeMax) 's] = ' num2str(kurtInnerZoom)])
xlim([periodeMin periodeMax])

%% 8. Chargement des données Normal (baseline)
dataNormal = load(fullfile(matlabroot, 'toolbox', 'predmaint', ...
    'predmaintdemos', 'bearingFaultDiagnosis', ...
    'train_data', 'baseline_1.mat'));

xNormal = dataNormal.bearing.gs;
fsNormal = dataNormal.bearing.sr;
tNormal = (0:length(xNormal)-1)/fsNormal;

[pEnvNormal, fEnvNormal] = envspectrum(xNormal, fsNormal);

%% FONCTION LOCALE 
function helperPlotCombs(ncomb, f0)
    ax = axis;
    hold on
    couleurs = {'r--', 'm--', 'g--', 'c--'}; 
    for j = 1:length(f0)
        for k = 1:ncomb
            xline_pos = f0(j) * k;
            plot([xline_pos xline_pos], ax(3:4), couleurs{mod(j-1,length(couleurs))+1}, 'LineWidth', 1)
        end
    end
    hold off
    axis(ax)
end

dataOuter = load(fullfile(matlabroot, 'toolbox', 'predmaint', ...
    'predmaintdemos', 'bearingFaultDiagnosis', ...
    'train_data', 'OuterRaceFault_2.mat'));
xOuter = dataOuter.bearing.gs;
fsOuter = dataOuter.bearing.sr;
tOuter = (0:length(xOuter)-1)/fsOuter;
[pEnvOuter, fEnvOuter, xEnvOuter, tEnvOuter] = envspectrum(xOuter, fsOuter);

%% KURTOSIS SUR LA PERIODE 
kurtInner  = kurtosisSurPeriode(xInner,  fsInner,  periodeMin, periodeMax);
kurtNormal = kurtosisSurPeriode(xNormal, fsNormal, periodeMin, periodeMax);
kurtOuter  = kurtosisSurPeriode(xOuter,  fsOuter,  periodeMin, periodeMax);

figure
subplot(3, 1, 1)
plot(tInner, xInner)
ylabel('Acceleration (g)')
title(['Inner Race Fault, kurtosis [' num2str(periodeMin) '-' num2str(periodeMax) 's] = ' num2str(kurtInner)])
xlim([periodeMin periodeMax])

subplot(3, 1, 2)
plot(tNormal, xNormal)
ylabel('Acceleration (g)')
title(['Normal, kurtosis [' num2str(periodeMin) '-' num2str(periodeMax) 's] = ' num2str(kurtNormal)])
xlim([periodeMin periodeMax])

subplot(3, 1, 3)
plot(tOuter, xOuter)
xlabel('Time (s)')
ylabel('Acceleration (g)')
title(['Outer Race Fault, kurtosis [' num2str(periodeMin) '-' num2str(periodeMax) 's] = ' num2str(kurtOuter)])
xlim([periodeMin periodeMax])

level = 9;
figure
kurtogram(xOuter, fsOuter, level)

figure
wc = 128;
pkurtosis(xOuter, fsOuter, wc)

[~, ~, ~, fc, ~, BW] = kurtogram(xOuter, fsOuter, level);

bpf = designfilt('bandpassfir', 'FilterOrder', 200, 'CutoffFrequency1', fc-BW/2, ...
    'CutoffFrequency2', fc+BW/2, 'SampleRate', fsOuter);
xOuterBpf = filter(bpf, xOuter);
[pEnvOuterBpf, fEnvOuterBpf, xEnvOuterBpf, tEnvBpfOuter] = envspectrum(xOuter, fsOuter, ...
    'FilterOrder', 200, 'Band', [fc-BW/2 fc+BW/2]);

%%  KURTOSIS DU SIGNAL FILTRE SUR LA MEME PERIODE 
kurtOuterBpf = kurtosisSurPeriode(xOuterBpf, fsOuter, periodeMin, periodeMax);


subplot(2, 1, 1)
plot(tOuter, xOuter, tEnvOuter, xEnvOuter)
ylabel('Acceleration (g)')
title(['Raw Signal: Outer Race Fault, kurtosis [' num2str(periodeMin) '-' num2str(periodeMax) 's] = ', num2str(kurtOuter)])
xlim([periodeMin periodeMax])
legend('Signal', 'Envelope')

subplot(2, 1, 2)
plot(tOuter, xOuterBpf, tEnvBpfOuter, xEnvOuterBpf)
ylabel('Acceleration (g)')
xlim([periodeMin periodeMax])
xlabel('Time (s)')
title(['Bandpass Filtered Signal: Outer Race Fault, kurtosis [' num2str(periodeMin) '-' num2str(periodeMax) 's] = ', num2str(kurtOuterBpf)])
legend('Signal', 'Envelope')

