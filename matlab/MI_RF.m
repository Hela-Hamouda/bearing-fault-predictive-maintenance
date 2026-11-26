
clear; clc; close all;
rng(42);

%%  PARAMETRES 
dossierTrain = 'C:\Users\DELL\Downloads\RollingElementBearingFaultDiagnosis-Data-master\train_data';

windowDuration = 0.1;
overlapRatio   = 0.5;

n_elements  = 8;
d_roller    = 0.235;
D_pitch     = 1.245;
phi_contact = 0;
fr_default  = 25;

nBinsMI = 10;    % nombre de bins pour discretiser les features continues (calcul MI)
topKratio = 0.4; % on prend le top 40% de chaque methode (MI et RF)

%%  EXTRACTION DES FEATURES (FFT) SUR TOUS LES FICHIERS 
filesAll = dir(fullfile(dossierTrain, '*.mat'));
allW = {};

for i = 1:numel(filesAll)
    filePath = fullfile(filesAll(i).folder, filesAll(i).name);
    Sfile = load(filePath);
    champsFile = fieldnames(Sfile);
    donneesFile = Sfile.(champsFile{1});

    sig = donneesFile.gs;
    fs_local = donneesFile.sr;

    if isempty(sig)
        continue;
    end

    [~, nomBase] = fileparts(filesAll(i).name);
    if contains(nomBase, 'Inner', 'IgnoreCase', true)
        label = "Inner Race Fault";
    elseif contains(nomBase, 'Outer', 'IgnoreCase', true)
        label = "Outer Race Fault";
    elseif contains(nomBase, 'baseline', 'IgnoreCase', true)
        label = "Normal";
    else
        label = "Unknown";
    end

    BPFI_val = getFieldOrNaN(donneesFile, 'BPFI');
    BPFO_val = getFieldOrNaN(donneesFile, 'BPFO');
    FTF_val  = getFieldOrNaN(donneesFile, 'FTF');
    BSF_val  = getFieldOrNaN(donneesFile, 'BSF');

    if isnan(BPFI_val) || isnan(BPFO_val) || isnan(BSF_val) || isnan(FTF_val)
        ratio = d_roller/D_pitch * cos(phi_contact);
        BPFI_val = (n_elements/2) * fr_default * (1 + ratio);
        BPFO_val = (n_elements/2) * fr_default * (1 - ratio);
        BSF_val  = (D_pitch/(2*d_roller)) * fr_default * (1 - ratio^2);
        FTF_val  = (fr_default/2) * (1 - ratio);
    end

    WIN_LEN = floor(windowDuration * fs_local);
    WIN_HOP = floor(WIN_LEN * (1 - overlapRatio));
    nWin = floor((numel(sig) - WIN_LEN) / WIN_HOP) + 1;

    if nWin < 1
        warning('Signal trop court pour une fenêtre : %s', filesAll(i).name);
        continue;
    end

    for w = 1:nWin
        idx = (w-1)*WIN_HOP + (1:WIN_LEN);
        segment = sig(idx);

        % --- extraction des features 
        feats = extractWindowFeatures(segment, fs_local, BPFI_val, BPFO_val, BSF_val, FTF_val, fr_default);

        fw = struct();
        fw.Label     = label;
        fw.FileName  = string(filesAll(i).name);
        fw.WindowIdx = w;
        fw.fs        = fs_local;
        fw.BPFI      = BPFI_val;
        fw.BPFO      = BPFO_val;
        fw.FTF       = FTF_val;
        fw.BSF       = BSF_val;

        fnames = fieldnames(feats);
        for k = 1:numel(fnames)
            fw.(fnames{k}) = feats.(fnames{k});
        end

        allW{end+1} = fw; 
    end

    fprintf('[fenêtres] %-30s | fs=%.0f Hz | %d fenêtres\n', filesAll(i).name, fs_local, nWin);
end

T = struct2table([allW{:}]);
fprintf('\nExtraction terminee : %d lignes x %d colonnes\n\n', height(T), width(T));

%%  SELECTION PAR MI + RF (methode combinee) 

metadata_cols = {'Label','FileName','WindowIdx','fs','BPFI','BPFO','FTF','BSF'};

temporal_cols = {'Mean','Std','Variance','RMS','Skewness','Kurtosis', ...
                  'Peak','Peak2Peak','CrestFactor','ShapeFactor', ...
                  'ImpulseFactor','ClearanceFactor','ZeroCrossingRate', ...
                  'SignalEntropy'};

spectral_cols = {'PeakFrequency','SpectralCentroid','SpectralBandwidth', ...
                  'SpectralSkewness','SpectralKurtosis','SpectralFlatness', ...
                  'SpectralEntropy','BandEnergyRatio1','BandEnergyRatio2', ...
                  'BandEnergyRatio3','BandEnergyRatio4','BPFIAmp','BPFOAmp', ...
                  'BSFAmp','BSF2xAmp','FTFAmp','FrAmp','EnvNoiseFloor', ...
                  'IOLogRatio','IBLogRatio','OBLogRatio'};

X_temp = T{:, temporal_cols};
X_spec = T{:, spectral_cols};
y = categorical(T.Label);

fprintf('Calcul MI + RF (features temporelles)...\n');
impTemporal = miRfFeatureImportance(X_temp, y, temporal_cols, nBinsMI);

fprintf('Calcul MI + RF (features spectrales)...\n');
impSpectral = miRfFeatureImportance(X_spec, y, spectral_cols, nBinsMI);

selTemporal = selectTopCombined(impTemporal, topKratio);
selSpectral = selectTopCombined(impSpectral, topKratio);

fprintf('\nFeatures temporelles retenues (%d/%d):\n', numel(selTemporal), numel(temporal_cols));
disp(selTemporal)
fprintf('Features spectrales retenues (%d/%d):\n', numel(selSpectral), numel(spectral_cols));
disp(selSpectral)

%%Tableau final : Temporel / Spectral separes 
out = T(:, metadata_cols);

for i = 1:numel(selTemporal)
    c = selTemporal{i};
    out.(['Temporal_' c]) = T.(c);
end

for i = 1:numel(selSpectral)
    c = selSpectral{i};
    out.(['Spectral_' c]) = T.(c);
end

fprintf('\nDimensions finales (out) : %d lignes x %d colonnes\n', height(out), width(out));

%%  EXPORT CSV 
writetable(out, 'bearing_features_selected_MIRF.csv');
writetable([impTemporal; impSpectral], 'feature_importance_MIRF.csv');
fprintf('\nCSV exportes dans : %s\n', pwd);


%  FONCTIONS LOCALES

function val = getFieldOrNaN(s, fieldName)
    if isfield(s, fieldName)
        val = s.(fieldName);
    else
        val = NaN;
    end
end

function feats = extractWindowFeatures(seg, fs, BPFI, BPFO, BSF, FTF, fr)
    N = length(seg);

    feats.Mean            = mean(seg);
    feats.Std             = std(seg);
    feats.Variance        = var(seg);
    feats.RMS             = rms(seg);
    feats.Skewness        = skewness(seg);
    feats.Kurtosis        = kurtosis(seg);
    feats.Peak            = max(abs(seg));
    feats.Peak2Peak       = peak2peak(seg);
    feats.CrestFactor     = feats.Peak / feats.RMS;
    feats.ShapeFactor     = feats.RMS / mean(abs(seg));
    feats.ImpulseFactor   = feats.Peak / mean(abs(seg));
    feats.ClearanceFactor = feats.Peak / (mean(sqrt(abs(seg))))^2;
    feats.ZeroCrossingRate = sum(abs(diff(sign(seg))) > 0) / N;

    [counts, ~] = histcounts(seg, 30, 'Normalization', 'probability');
    counts = counts(counts > 0);
    feats.SignalEntropy = -sum(counts .* log2(counts));

    %  FFT du signal brut
    Y = fft(seg);
    P2 = abs(Y/N);
    P1 = P2(1:floor(N/2)+1);
    P1(2:end-1) = 2*P1(2:end-1);
    freqs = fs*(0:floor(N/2))/N;
    Ptot = P1 / sum(P1);

    feats.PeakFrequency = freqs(find(P1 == max(P1), 1));
    feats.SpectralCentroid  = sum(freqs' .* Ptot);
    feats.SpectralBandwidth = sqrt(sum(((freqs' - feats.SpectralCentroid).^2) .* Ptot));
    feats.SpectralSkewness  = sum(((freqs' - feats.SpectralCentroid).^3) .* Ptot) / (feats.SpectralBandwidth^3 + eps);
    feats.SpectralKurtosis  = sum(((freqs' - feats.SpectralCentroid).^4) .* Ptot) / (feats.SpectralBandwidth^4 + eps);
    feats.SpectralFlatness  = geomean(P1 + eps) / (mean(P1) + eps);

    Pnz = Ptot(Ptot > 0);
    feats.SpectralEntropy = -sum(Pnz .* log2(Pnz));

    nyq = fs/2;
    edges = linspace(0, nyq, 5);
    bandEnergy = zeros(1,4);
    for b = 1:4
        idxBand = freqs >= edges(b) & freqs < edges(b+1);
        bandEnergy(b) = sum(P1(idxBand).^2);
    end
    bandEnergy = bandEnergy / (sum(bandEnergy) + eps);
    feats.BandEnergyRatio1 = bandEnergy(1);
    feats.BandEnergyRatio2 = bandEnergy(2);
    feats.BandEnergyRatio3 = bandEnergy(3);
    feats.BandEnergyRatio4 = bandEnergy(4);

    % ---- FFT du spectre d'enveloppe (pour BPFI/BPFO/BSF/FTF) ----
    envSignal = abs(hilbert(seg));
    envSignal = envSignal - mean(envSignal);
    Yenv = fft(envSignal);
    Penv2 = abs(Yenv/N);
    Penv1 = Penv2(1:floor(N/2)+1);
    Penv1(2:end-1) = 2*Penv1(2:end-1);

    tol = 2;
    feats.BPFIAmp  = getAmpNear(freqs, Penv1, BPFI, tol);
    feats.BPFOAmp  = getAmpNear(freqs, Penv1, BPFO, tol);
    feats.BSFAmp   = getAmpNear(freqs, Penv1, BSF, tol);
    feats.BSF2xAmp = getAmpNear(freqs, Penv1, 2*BSF, tol);
    feats.FTFAmp   = getAmpNear(freqs, Penv1, FTF, tol);
    feats.FrAmp    = getAmpNear(freqs, Penv1, fr, tol);

    feats.EnvNoiseFloor = median(Penv1);
    feats.IOLogRatio = log((feats.BPFIAmp + eps) / (feats.BPFOAmp + eps));
    feats.IBLogRatio = log((feats.BPFIAmp + eps) / (feats.BSFAmp + eps));
    feats.OBLogRatio = log((feats.BPFOAmp + eps) / (feats.BSFAmp + eps));
end

function amp = getAmpNear(freqs, spec, targetFreq, tol)
    idx = freqs >= (targetFreq - tol) & freqs <= (targetFreq + tol);
    if any(idx)
        amp = max(spec(idx));
    else
        amp = 0;
    end
end


%  SELECTION DE FEATURES : MUTUAL INFORMATION + RANDOM FOREST

function importanceTable = miRfFeatureImportance(X, y, colNames, nBins)
    nFeatures = size(X, 2);

    % ---- 1. Mutual Information par feature (formule (1) de l'article) ----
    miScores = zeros(nFeatures, 1);
    for j = 1:nFeatures
        miScores(j) = computeMI(X(:,j), y, nBins);
    end

    % ---- 2. Random Forest importance (reduction de Gini, formule (2)) ----
    rfModel = TreeBagger(300, X, y, ...
        'Method', 'classification', ...
        'OOBPredictorImportance', 'on', ...
        'PredictorSelection', 'curvature');
    rfScores = rfModel.OOBPermutedPredictorDeltaError';

    importanceTable = table(colNames(:), miScores, rfScores, ...
        'VariableNames', {'Feature', 'MI_Score', 'RF_Score'});
end

function mi = computeMI(x, y, nBins)
    % Discretisation de la feature continue en nBins
    edges = linspace(min(x), max(x), nBins+1);
    edges(end) = edges(end) + eps;
    xBinned = discretize(x, edges);
    xBinned(isnan(xBinned)) = 1;

    yCodes = double(y);
    nClasses = numel(categories(y));

    jointCounts = zeros(nBins, nClasses);
    for i = 1:length(x)
        jointCounts(xBinned(i), yCodes(i)) = jointCounts(xBinned(i), yCodes(i)) + 1;
    end

    N = length(x);
    pxy = jointCounts / N;
    px = sum(pxy, 2);
    py = sum(pxy, 1);

    mi = 0;
    for i = 1:nBins
        for j = 1:nClasses
            if pxy(i,j) > 0
                mi = mi + pxy(i,j) * log2(pxy(i,j) / (px(i)*py(j) + eps));
            end
        end
    end
end

function selected = selectTopCombined(importanceTable, topKratio)
    n = height(importanceTable);
    k = max(2, ceil(n * topKratio));

    sortedMI = sortrows(importanceTable, 'MI_Score', 'descend');
    topMI = sortedMI.Feature(1:k);

    sortedRF = sortrows(importanceTable, 'RF_Score', 'descend');
    topRF = sortedRF.Feature(1:k);

    % Union des deux classements (methode "optimale" de l'article, section VII)
    selected = unique([topMI; topRF], 'stable');
end