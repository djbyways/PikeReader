function [ circ_xdata, circ_ydata ] = prepare_circle( r, x_c, y_c )
%UNTITLED2 Summary of this function goes here
%   prepares xdata, ydata for circle plotting
theta = linspace(0,2*pi);
circ_xdata = r*cos(theta) + x_c;
circ_ydata = r*sin(theta) + y_c;
end

