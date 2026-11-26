function [EFL, FFD, BFD]  = Lensmaker(R1, R2, d, ref_index)
% Lensmaker's equation for thick lens
%   R1, R2 first and second lens surface curvature, sign convention: (+) center of curvature is further along in the direction of the ray travel
%     IMPORTANT: inf for flat surface
%   d the thickness of the lens (the distance along the lens axis between the two surface vertices)
%   ref_index refractive index - dispersion must be calculated externaly
% output: effective focal length (from principal plains), front and back focal distances

nmin1 = ref_index - 1;

EFL = 1/(nmin1*(1/R1 - 1/R2 + nmin1*d / (ref_index * R1 *R2)));
FFD = EFL *(1 + nmin1*d / (ref_index *R2));
BFD = EFL *(1 - nmin1*d / (ref_index *R1));
end

