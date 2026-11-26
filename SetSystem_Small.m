function S = SetSystem_Small
%  This function creates initial structure for objective and CCD
%  parameters for smaller chamber - MW & JA & GD & JS experiment..
%  All lengths are in [ mm ]
%  The origin of the coordinate system is in the center of the trap.
%

% Parameters of lens aspherised achromat + long f from Mr. Wódka workshop:
% S.D    = 12;            % lens diametr. Actually defined by the inner diameter of the objective tube 
                        % nominal according to drawing is 12
                        % big chaber objectives: 11.88
                        % whole lens from Mr. Wódka workshop - www.poioptyka.com.pl:
                        % 12.4 - 0.2 is the edge cut --> 0.14142 in diam. and thickness
                        % Setting 15 is sometimes convenient for calculations
% S.R(1)    = 10.3; % radius of lens curvature first lens
S.lens_2_R(1)    = 30.9; % 1st radius of second lens curvature
S.lens_2_R(2)    = inf; % 2st radius of second lens curvature - flat

% S.tc   = 1.975+0.2;  % thickness of the lenses barrel - this parameter -
                 % is uniquely determined by the radius of curvature,
                 % diameter of the lens and thickness of the whole lens along
                 % optical axes & 1.8 by GD
                 % + shift caused by reduced inner diameter of the tube
S.lens_d    = 5.1;  % the thickness of the 2nd lens (the distance along the lens axis between the two surface vertices)
% Distances:
S.R_dis_Ring = 29.68/2; % outer radius of electrodes distancing ring (spacer)
S.R_midl_El  = 29.64/2;  % outer radius of midle electrode of trap

% S.l1   = 17.33;   %  Distance between center of the trap and  first lens
% S.ll   = 37.4;   % Distance between lenses apex-apex + optical length in polarizer - small chamber
% S.ll   = 37.4+1.3;   % Distance between lenses apex-apex + optical length in polarizer - big chamber
% S.ld2  = 58.3 + S.l1; % 58.3 - distence from first lens to second diafragm  %76.6; % Distance to second diaphragm
 
S.lambda = [];  %Wavelength of incident ray; lambda can have the structure of RGB lambda(1:3) = [R,G,B] but so far it does not;
% S.N  =   20;    % number of points per border side
% Effective lens aperture (diameter) % 11.8 suggested by GD
% S.efD  = effective_aperture(S.D/2,S.tc,S.l1,S.lambda,25); % it is calculated in PikeReader for each color

% First Diaphragm
% S.dW   = 8.96;    % width of trap large window - cord of S.R_midl_El
% S.dH   = 4.27;    % height of trap large window (4.2 by design)
S.spacers_outer_edge_distance = 4.3; % disance between the outer edges of top and bottom spasers
% S.ld   = 23.7/2;   % Distance between the trap AXIS and the trap large window top/botom inner edge
S.dHAperture_tan = 0.5*S.spacers_outer_edge_distance/S.R_dis_Ring; % tan of the half-aperture (elevation) angle (~NA)

% Second diaphragm
% S.RDph  = 1;   % Radius of aperture - small chamber
% S.RDph  = 10; %0.5;   % Radius of aperture - big chamber 10 - aperture removed
% S.W2    = 1;   % thickness of the diaphragm wall
% CCD parameters
% S.lCCD = 82.8; % Distance to CCD detector
S.CCDPH = 480; % height of CCD [ Pix ]
S.CCDPW = 640; % width of CCD [Pix ]
S.PixSize = 7.4e-3; % Pixel size[ mm ] Pike
% S.CCDH = S.CCDPH * S.PixSize;  % height of CCD
% S.CCDW = S.CCDPW * S.PixSize;  % width  of CCD

% 'Waves' structure
% red
S.Wr.wavelength = 657; % laser diode
S.Wr.theta = 0; % right to left versus the camera
S.Wr.polarization = 1; % p aka H
% green
% S.Wg.wavelength = 488; % blue Ar+ laser leak into green channel
S.Wg.wavelength = 447; % blue diode laser leak into green channel
S.Wg.polarization = 0; % s aka V
S.Wg.theta = pi; %  left to right versus the camera
% blue
S.Wb.wavelength = 447; % blue diode laser
S.Wb.polarization = 0; % s aka V
S.Wb.theta = pi; % left to right versus the camera
% back focal distance for the aberrated 2nd lens @ wavelengths from Waves structure 
[~, ~, S.lens_2_BFD_red]  = Lensmaker(S.lens_2_R(1), S.lens_2_R(2), S.lens_d, Calculate_m(22,S.Wr.wavelength, 'BK7'));
[~, ~, S.lens_2_BFD_green]  = Lensmaker(S.lens_2_R(1), S.lens_2_R(2), S.lens_d, Calculate_m(22,S.Wg.wavelength, 'BK7'));
[~, ~, S.lens_2_BFD_blue]  = Lensmaker(S.lens_2_R(1), S.lens_2_R(2), S.lens_d, Calculate_m(22,S.Wb.wavelength, 'BK7'));

