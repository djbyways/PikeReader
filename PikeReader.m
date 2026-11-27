function varargout = PikeReader(varargin)
%  The PikeReader code was originally envisioned and written by Gennadiy
%  Derkachov, and it was much worked on and sped-up (C++/Cuda) by Tomasz Jakubczyk as student
%  practices and engineering thesis.
%  Changes for optical system with aspheric lenses and various touch-ups
%  were introduced by Daniel Jakubczyk
%  The cross connected MRFin project was very signifficantly and fruitfully worked on
%  by Szymon Migacz - some codes overlap, hence the acknowledgment
%  All the work was carried out as part of scientific research conducted 
%  at the Institute of Physics of the Polish Academy of Sciences.

% Generally the code serves to process the movie of, so called, Mie scattering on a microdroplet,
% recorded with the Pike camera (so the code name) using ARW6 codec (16-bit raw image frames)
% Knowing the geometry of the setup(s) (configuration SetSystem_Big/Small and definition with "Viewport")
% it is possible to assign an angle to each pixel and accout for the non-perpendicular illumination.
% It is also necessary to define ROI, in particular to exclude regions with
% artifacts, and to show the region (for each color) from which the background is calculated (it is split to left and right 
% due to peculiarities of the sensor). The background is subtracted from each frame and the frames are summed/averaged over 
% elevation angles above/below the equatorial plane (negligible decay of intensity. 
% The intensity vs. angle for each color channel is smoother/interpolated to 700 points and returned as separate vectors. 

% Last Modified by GUIDE v2.5 23-Sep-2020 16:05:45

% Begin initialization code - DO NOT EDIT
gui_Singleton = 1;
gui_State = struct('gui_Name',       mfilename, ...
                   'gui_Singleton',  gui_Singleton, ...
                   'gui_OpeningFcn', @PikeReader_OpeningFcn, ...
                   'gui_OutputFcn',  @PikeReader_OutputFcn, ...
                   'gui_LayoutFcn',  [] , ...
                   'gui_Callback',   []);
if nargin && ischar(varargin{1})
    gui_State.gui_Callback = str2func(varargin{1});
end

if nargout
    [varargout{1:nargout}] = gui_mainfcn(gui_State, varargin{:});
else
    gui_mainfcn(gui_State, varargin{:});
end
% End initialization code - DO NOT EDIT


% --- Executes just before PikeReader is made visible.
function PikeReader_OpeningFcn(hObject, eventdata, handles, varargin)
% This function has no output args, see OutputFcn.
% hObject    handle to figure
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% varargin   command line arguments to PikeReader (see VARARGIN)
% UIWAIT makes PikeReader wait for user response (see UIRESUME)
% uiwait(handles.Fig1);
% Choose default command line output for PikeReader
handles.output = hObject;

SystemChoices = {'Bigger Chamber', 'Smaller Chamber'};
[Selection,~] = listdlg('Name','System Selection','PromptString','Choose your system:','SelectionMode','single','ListSize',[150 70],'ListString',SystemChoices);
switch Selection % calls SetSytem_*.m functions
    case 1
        handles.S=SetSystem_Big; % handles.S... describe setup settings: lenses and trap geometry, illumination parameters etc., detailed description in SetSystem_.m   
    case 2
        handles.S=SetSystem_Small;
end

handles.fn = []; % full file name
handles.sF = []; % summed frames
handles.hl = []; % handles of Viewfinder (aimer) lines and circles drawing
handles.hImSh = []; % handles to imshow object
Frame = FrameRider(hObject,handles); % a frame read from a movie
handles.cF = Frame; % current movie frame
handles.lens_axis   = [70,320,240]; % Lens axis position on CCD: "Newton ring" radius; lens centre, estimated from "Newton rings" [in pixels]
handles.R_hor_line_shY  = 0; % Viewfinder red channel horizontal line vertical shift on CCD in pixels
handles.B_hor_line_shY  = 0; % Viewfinder blue channel horizontal line vertical shift on CCD in pixels
handles.LW   = 0;
handles.CCD_x_angle_span = zeros(handles.S.CCDPW,2);
% handles for masks - 640x480 logical matrices
handles.BWR = [];
handles.BWG = [];
handles.BWB = [];
handles.BackgroundMaskR = [];
handles.BackgroundMaskG = [];
handles.BackgroundMaskB = [];
% handles for mask borders - two-column matrices
handles.R_position = [];
handles.G_position = [];
handles.B_position = [];
handles.BackgroundMask_positionR = [];
handles.BackgroundMask_positionG = [];
handles.BackgroundMask_positionB = [];

% Declaration of correction matrices --> will be modified if necessary
handles.ICR = single(ones(handles.S.CCDPH,handles.S.CCDPW));   
handles.ICG = single(ones(handles.S.CCDPH,handles.S.CCDPW));
handles.ICB = single(ones(handles.S.CCDPH,handles.S.CCDPW));

% set edboxes to values predefined in SetSystem
set(handles.edlens_axis,'string',num2str(handles.lens_axis));
set(handles.edViewport,'string',['250',', 130',', 110']);

set(handles.edR,'string',num2str(handles.S.Wr.wavelength));
set(handles.edG,'string',num2str(handles.S.Wg.wavelength));
set(handles.edB,'string',num2str(handles.S.Wb.wavelength));

set(handles.pmPol_R,'Value',handles.S.Wr.polarization+1);
set(handles.pmPol_G,'Value',handles.S.Wg.polarization+1);
set(handles.pmPol_B,'Value',handles.S.Wb.polarization+1);

set(handles.pmDir_R,'Value',handles.S.Wr.theta/pi+1);
set(handles.pmDir_G,'Value',handles.S.Wg.theta/pi+1);
set(handles.pmDir_B,'Value',handles.S.Wb.theta/pi+1);

handles = Draw(hObject,handles); %  initialization of frame and Viewfinder display
% Update handles structure
guidata(hObject, handles);


% --- Outputs from this function are returned to the command line.
function varargout = PikeReader_OutputFcn(hObject, eventdata, handles) 
% varargout  cell array for returning output args (see VARARGOUT);
% hObject    handle to figure
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Get default command line output from handles structure
varargout{1} = handles.output;


% ============ My functions - the more ">"s the more important ============

% --->> Reads frame from the movie; uses dedicated mex files 
function Frame = FrameRider(hObject,handles)
if isempty( handles.fn ) % In case when movie is not loaded
     Frame = zeros(handles.S.CCDPH,handles.S.CCDPW,3);   
else
     mov = AviReadPike_Split( handles.fn,handles.nom );
     %munlock('avimex_Split');
     %clear('avimex_Split');
     %clear mex;
     %clear functions;
     Frame =  single(squeeze( mov ));
     %drawnow;
     %pause(0.1);
end


% --->> displays a frame (sum) and initializes plots of Viwefinder lines on top
function handles = Draw(hObject,handles)
    if get(handles.chSumFrames,'value') % checks "Show frames' sum" checkbox
        if ~isempty(handles.sF)
            temp = handles.sF; % prepares frames' sum for display
        else % if there isn't sum of frame, then displays the current frame instead
            h = errordlg('Frames` Sum not found','Workspace Error'); uiwait(h);
            temp = handles.cF;
            set(handles.chSumFrames,'value',0)
        end
    else % otherwise prepare the current frame
        temp = handles.cF;
    end
    Frame =  zeros(size(temp));
    % Choosing the channel of observation 
    if get(handles.chR,'value')
        Frame(:,:,1) = temp(:,:,1);
    end
    if get(handles.chG,'value')
        Frame(:,:,2) = temp(:,:,2);
    end
    if get(handles.chB,'value')
        Frame(:,:,3) = temp(:,:,3);
    end
    
    if get(handles.chAdjust,'value')
        Frame = Frame.*str2double( get(handles.edAdjust,'string')); % Manual correction of the image brightness
    end
   
    if isempty( handles.hImSh )
        if isempty( handles.fn ) % If there is no path, then show the empty frame
           handles.hImSh = imshow( handles.cF);
        else
           handles.hImSh = imshow(uint16(Frame));
        end
        if isempty(handles.hl) % if there is no handles of Viewfinder lines drawing
% Viewfinder main declaration: creation of empty plot objects in the displayed picture - sitting on top of the frame image - with handles for manipulation
% handles.hl are handles to plots, so inherit appropriate internal structure
            hold on;
            % first (red) channel 
            handles.hl(1) = plot( [0, 0],[0, 0],'color','w' ); % this will hold a rectangle, hl are handles to plots
            handles.hl(2) = plot( [0, 0],[0, 0],'color','w' ); % this will hold a circle
            handles.hl(3) = plot( [0, 0],[0, 0],'color','w' );
            % second channel
            handles.hl(4) = plot( [0, 0],[0, 0],'color','y' );
            handles.hl(5) = plot( [0, 0],[0, 0],'color','y' );
            handles.hl(6) = plot( [0, 0],[0, 0],'color','r' );
            % third channel
            handles.hl(7) = plot( [0, 0],[0, 0],'color','y' );
            handles.hl(8) = plot( [0, 0],[0, 0],'color','y' );
            handles.hl(9) = plot( [0, 0],[0, 0],'color','y' );
            hold off;
            guidata(hObject, handles);
        end
    else
        if isempty( handles.fn )
           set(handles.hImSh,'Cdata',handles.cF);
        else
           set(handles.hImSh,'Cdata',uint16(Frame));
        end
    end
    % If viewfinder checkbox is active then draw theoretical image
    if get(handles.chSight,'value')
       
        % setting the wavelength value
        if get(handles.chR,'value')
            handles.S.lambda = str2double(get(handles.edR,'string'));
            handles.ChKey = 1; % channel no. key
            guidata(hObject,handles);
                handles = Sight(hObject,handles); % --->>> prepares the Viewfinder display
        else
            set(handles.hl(1),'xdata',[0,0],'ydata',[0,0]);
            set(handles.hl(2),'xdata',[0,0],'ydata',[0,0]);
            set(handles.hl(3),'xdata',[0,0],'ydata',[0,0]);
        end
        
        if get(handles.chG,'value')
            handles.S.lambda = str2double(get(handles.edG,'string'));
            handles.ChKey = 2;
             guidata(hObject,handles);
                handles = Sight(hObject,handles);  
        else
            set(handles.hl(4),'xdata',[0,0],'ydata',[0,0]);
            set(handles.hl(5),'xdata',[0,0],'ydata',[0,0]);
            set(handles.hl(6),'xdata',[0,0],'ydata',[0,0]);
        end
        
        if get(handles.chB,'value')
            handles.S.lambda = str2double(get(handles.edB,'string'));
            handles.ChKey = 3;
            guidata(hObject,handles);
                handles = Sight(hObject,handles);
        else
            set(handles.hl(7),'xdata',[0,0],'ydata',[0,0]);
            set(handles.hl(8),'xdata',[0,0],'ydata',[0,0]);
            set(handles.hl(9),'xdata',[0,0],'ydata',[0,0]);
        end
        guidata(hObject,handles)
    end
    
    
% --->> Reads the Viewfinder edit filds and displays the Viewfinder
function handles = Sight(hObject,handles)
 % getting the lens axis position from edlens_axis edit value field
 handles.lens_axis = str2num(get(handles.edlens_axis,'string'));
 % getting the Viewport top/bottom position
  vel = str2num(get(handles.edViewport,'string')); % reading a comma separated string from edViewport (old:edCCD) edit value field
  handles.vert_lines_rel_position = vel(1);
  handles.R_hor_line_shY = vel(2); % Viewfinder red channel horizontal line vertical shift on CCD in pixels
  handles.B_hor_line_shY = vel(3); % Viewfinder blue channel horizontal line vertical shift on CCD in pixels
 
handles = DrawTheorImage(hObject,handles); % --->>> displays the Viewfinder
guidata(hObject,handles);


%--->>> Displays the Viewfinder and returns handles.THETA_* matrices
function handles = DrawTheorImage(hObject,handles)
% drawing circle for lens axis finding -- input: r, xc,yc; output: xdata, ydata
[handles.R1(1,:), handles.R1(2,:)] = prepare_circle(handles.lens_axis(1), handles.lens_axis(2), handles.lens_axis(3));

% drawing the rectangles
handles.Rect2x= [handles.lens_axis(2)-handles.vert_lines_rel_position handles.lens_axis(2)+handles.vert_lines_rel_position ...
    handles.lens_axis(2)+handles.vert_lines_rel_position handles.lens_axis(2)-handles.vert_lines_rel_position handles.lens_axis(2)-handles.vert_lines_rel_position]; % xdata (x-coordinates) for Viewfinder rectangle
handles.Rect2y= [handles.lens_axis(3)+handles.B_hor_line_shY handles.lens_axis(3)+handles.B_hor_line_shY ...
    handles.lens_axis(3)-handles.B_hor_line_shY handles.lens_axis(3)-handles.B_hor_line_shY handles.lens_axis(3)+handles.B_hor_line_shY]; % ydata (y-coordinates) for Viewfinder rectangle
handles.Rect1x= handles.Rect2x;
handles.Rect1y= [handles.lens_axis(3)+handles.R_hor_line_shY handles.lens_axis(3)+handles.R_hor_line_shY ...
    handles.lens_axis(3)-handles.R_hor_line_shY handles.lens_axis(3)-handles.R_hor_line_shY handles.lens_axis(3)+handles.R_hor_line_shY];

switch handles.ChKey
    case 1 % Red channel
         set(handles.hl(2),'xdata',handles.R1(1,:) ,... % white circle in the red channel
                           'ydata',handles.R1(2,:) );
         set(handles.hl(1),'xdata',handles.Rect1x,... % top & bottom white horizontal lines in red channel (actually a rectangle for masking purposes)
                           'ydata',handles.Rect1y); 
%          set(handles.hl(3),'xdata',[handles.B(2,:)-handles.shLW handles.B(2,:)+handles.shLW handles.B(2,1)-handles.shLW],...
%                            'ydata',[handles.B(1,:) flip(handles.B(1,:)) handles.B(1,1)]); % left & right white vertical lines in red channel
    case 2 % Green
         set(handles.hl(5),'xdata',handles.R1(1,:) ,... 
                           'ydata',handles.R1(2,:) ); % red circle in the green channel
         set(handles.hl(4),'xdata',handles.Rect2x,...
                           'ydata',handles.Rect2y); % red rectangle in green channel
%          set(handles.hl(6),'xdata',handles.L(1,:),...
%                            'ydata',handles.L(2,:)- handles.shY); % bottom red hor line in green channel
    case 3 % Blue
         set(handles.hl(8),'xdata',handles.R1(1,:) ,... % red circle in the blue channel
                           'ydata',handles.R1(2,:) );
         set(handles.hl(7),'xdata',handles.Rect2x,...
                           'ydata',handles.Rect2y); % top red hor line in blue channel
%          set(handles.hl(9),'xdata',handles.L(1,:),...
%                            'ydata',handles.L(2,:)- handles.shY); % botom red hor line in blue channel
    
end

% determination of angle/pixel
% since L2_BFL/L1_BFL=3.5, the max incidence elevation angle @ CCD is 2.9 deg
% and cos^2=0.0075 and delta_angle/delta_pixel=const in this region; then:
handles.B_hor_line_shY_calculated = (handles.S.lens_2_BFD_red*handles.R_hor_line_shY*handles.S.PixSize +...
    (handles.S.lens_2_BFD_red-handles.S.lens_2_BFD_blue)*handles.S.spacers_outer_edge_distance)/(handles.S.lens_2_BFD_blue*handles.S.PixSize); % distance in pixels becomes "double"
handles.angle_per_pixel = [atan(handles.S.dHAperture_tan)/handles.R_hor_line_shY, atan(handles.S.dHAperture_tan)/handles.B_hor_line_shY_calculated]; % taking chromatic aberration in to cosidertion: [red, green/blue]; radians

% the max azimuth incidence angle is 6.1 deg, and the nonlinearity error amounts to 0.6 pixel
CCD_angle_start = -handles.lens_axis(2)*handles.angle_per_pixel; % angle (radians) of the leftmost pixel (column)
handles.CCD_x_angle_span(:,1) = linspace(CCD_angle_start(1), CCD_angle_start(1)+handles.angle_per_pixel(1)*(handles.S.CCDPW-1), handles.S.CCDPW); % red pixel angles vector
handles.CCD_x_angle_span(:,2) = linspace(CCD_angle_start(2), CCD_angle_start(2)+handles.angle_per_pixel(2)*(handles.S.CCDPW-1), handles.S.CCDPW); % green/blue

handles.THETA_R = meshgrid(handles.CCD_x_angle_span(:,1), 1:handles.S.CCDPH); % red pixel matrix angles
handles.THETA_B = meshgrid(handles.CCD_x_angle_span(:,2), 1:handles.S.CCDPH); % blue
handles.THETA_G = handles.THETA_B; % green

guidata(hObject,handles)


%======================== GUI objects functions ========================

% --------------------- Main figure mouse functions -----------------------

% --- Executes on mouse motion over figure - except title and menu.
function Fig1_WindowButtonMotionFcn(hObject, eventdata, handles)
% hObject    handle to Fig1 (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% get(hObject,'CurrentPoint')

% --- Executes on mouse press over axes background - main PikeReader figure.
function axes1_ButtonDownFcn(hObject, eventdata, handles)
% hObject    handle to axes1 (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% get(hObject,'CurrentPoint')


% ----------------- Brightness & color channel settings ------------------

% ---> Executes on button press in chR - "Red" tickbox.
function chR_Callback(hObject, eventdata, handles)
% hObject    handle to chR (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
handles = Draw(hObject,handles);
% Hint: get(hObject,'Value') returns toggle state of chR

% ---> "Red" wavelength edit value field
function edR_Callback(hObject, eventdata, handles)
% hObject    handle to edR (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Hints: get(hObject,'String') returns contents of edR as text
%        str2double(get(hObject,'String')) returns contents of edR as a double
handles = Draw(hObject,handles);
% --- Executes during object creation, after setting all properties.
function edR_CreateFcn(hObject, eventdata, handles)
% hObject    handle to edR (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    empty - handles not created until after all CreateFcns called
% Hint: edit controls usually have a white background on Windows.
%       See ISPC and COMPUTER.
if ispc && isequal(get(hObject,'BackgroundColor'), get(0,'defaultUicontrolBackgroundColor'))
    set(hObject,'BackgroundColor','white');
end


% ---> Executes on button press in chG - "Green" tickbox.
function chG_Callback(hObject, eventdata, handles)
% hObject    handle to chG (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Hint: get(hObject,'Value') returns toggle state of chG
handles = Draw(hObject,handles);

% ---> "Green" wavelength edit value field
function edG_Callback(hObject, eventdata, handles)
% hObject    handle to edG (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Hints: get(hObject,'String') returns contents of edG as text
%        str2double(get(hObject,'String')) returns contents of edG as a double
handles = Draw(hObject,handles);
% --- Executes during object creation, after setting all properties.
function edG_CreateFcn(hObject, eventdata, handles)
% hObject    handle to edG (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    empty - handles not created until after all CreateFcns called

% Hint: edit controls usually have a white background on Windows.
%       See ISPC and COMPUTER.
if ispc && isequal(get(hObject,'BackgroundColor'), get(0,'defaultUicontrolBackgroundColor'))
    set(hObject,'BackgroundColor','white');
end


% ---> Executes on button press in chB - "Blue" tickbox.
function chB_Callback(hObject, eventdata, handles)
% hObject    handle to chB (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Hint: get(hObject,'Value') returns toggle state of chB
handles = Draw(hObject,handles);

% ---> "Blue" wavelength edit value field
function edB_Callback(hObject, eventdata, handles)
% hObject    handle to edB (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Hints: get(hObject,'String') returns contents of edB as text
%        str2double(get(hObject,'String')) returns contents of edB as a double
handles = Draw(hObject,handles);
% --- Executes during object creation, after setting all properties.
function edB_CreateFcn(hObject, eventdata, handles)
% hObject    handle to edB (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    empty - handles not created until after all CreateFcns called
% Hint: edit controls usually have a white background on Windows.
%       See ISPC and COMPUTER.
if ispc && isequal(get(hObject,'BackgroundColor'), get(0,'defaultUicontrolBackgroundColor'))
    set(hObject,'BackgroundColor','white');
end


% ---> Executes on button press in chAdjust - Brightness tickbox
function chAdjust_Callback(hObject, eventdata, handles)
% hObject    handle to chAdjust (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Hint: get(hObject,'Value') returns toggle state of chAdjust
handles = Draw(hObject,handles);


% ---> Brightness edit value field
function edAdjust_Callback(hObject, eventdata, handles)
% hObject    handle to edAdjust (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Hints: get(hObject,'String') returns contents of edAdjust as text
%        str2double(get(hObject,'String')) returns contents of edAdjust as a double
handles = Draw(hObject,handles);
% --- Executes during object creation, after setting all properties.
function edAdjust_CreateFcn(hObject, eventdata, handles)
% hObject    handle to edAdjust (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    empty - handles not created until after all CreateFcns called

% Hint: edit controls usually have a white background on Windows.
%       See ISPC and COMPUTER.
if ispc && isequal(get(hObject,'BackgroundColor'), get(0,'defaultUicontrolBackgroundColor'))
    set(hObject,'BackgroundColor','white');
end


% ---> Executes on selection change in pmPol_R - Red" polarisarion selection list.
function pmPol_R_Callback(hObject, eventdata, handles)
% hObject    handle to pmPol_R (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Hints: contents = cellstr(get(hObject,'String')) returns pmPol_R contents as cell array
%        contents{get(hObject,'Value')} returns selected item from pmPol_R
EntryNumber = get( handles.pmPol_R,'Value' );
handles.S.Wr.polarization = EntryNumber-1;
guidata(hObject, handles);

% --- Executes during object creation, after setting all properties.
function pmPol_R_CreateFcn(hObject, eventdata, handles)
% hObject    handle to pmPol_R (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    empty - handles not created until after all CreateFcns called
% Hint: popupmenu controls usually have a white background on Windows.
%       See ISPC and COMPUTER.
if ispc && isequal(get(hObject,'BackgroundColor'), get(0,'defaultUicontrolBackgroundColor'))
    set(hObject,'BackgroundColor','white');
end


% ---> Executes on selection change in pmDir_R - Red" direction selection list.
function pmDir_R_Callback(hObject, eventdata, handles)
% hObject    handle to pmDir_R (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Hints: contents = cellstr(get(hObject,'String')) returns pmDir_R contents as cell array
%        contents{get(hObject,'Value')} returns selected item from pmDir_R
EntryNumber = get( handles.pmDir_R,'Value' );
handles.S.Wr.theta = (EntryNumber-1)*pi;
guidata(hObject, handles);

% --- Executes during object creation, after setting all properties.
function pmDir_R_CreateFcn(hObject, eventdata, handles)
% hObject    handle to pmDir_R (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    empty - handles not created until after all CreateFcns called
% Hint: popupmenu controls usually have a white background on Windows.
%       See ISPC and COMPUTER.
if ispc && isequal(get(hObject,'BackgroundColor'), get(0,'defaultUicontrolBackgroundColor'))
    set(hObject,'BackgroundColor','white');
end


% ---> Executes on selection change in pmPol_G.
function pmPol_G_Callback(hObject, eventdata, handles)
% hObject    handle to pmPol_G (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Hints: contents = cellstr(get(hObject,'String')) returns pmPol_G contents as cell array
%        contents{get(hObject,'Value')} returns selected item from pmPol_G
EntryNumber = get( handles.pmPol_G,'Value' );
handles.S.Wg.polarization = EntryNumber-1;
guidata(hObject, handles);

% --- Executes during object creation, after setting all properties.
function pmPol_G_CreateFcn(hObject, eventdata, handles)
% hObject    handle to pmPol_G (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    empty - handles not created until after all CreateFcns called
% Hint: popupmenu controls usually have a white background on Windows.
%       See ISPC and COMPUTER.
if ispc && isequal(get(hObject,'BackgroundColor'), get(0,'defaultUicontrolBackgroundColor'))
    set(hObject,'BackgroundColor','white');
end


% ---> Executes on selection change in pmDir_G.
function pmDir_G_Callback(hObject, eventdata, handles)
% hObject    handle to pmDir_G (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Hints: contents = cellstr(get(hObject,'String')) returns pmDir_G contents as cell array
%        contents{get(hObject,'Value')} returns selected item from pmDir_G
EntryNumber = get( handles.pmDir_G,'Value' );
handles.S.Wg.theta = (EntryNumber-1)*pi;
guidata(hObject, handles);

% --- Executes during object creation, after setting all properties.
function pmDir_G_CreateFcn(hObject, eventdata, handles)
% hObject    handle to pmDir_G (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    empty - handles not created until after all CreateFcns called
% Hint: popupmenu controls usually have a white background on Windows.
%       See ISPC and COMPUTER.
if ispc && isequal(get(hObject,'BackgroundColor'), get(0,'defaultUicontrolBackgroundColor'))
    set(hObject,'BackgroundColor','white');
end


% ---> Executes on selection change in pmPol_B.
function pmPol_B_Callback(hObject, eventdata, handles)
% hObject    handle to pmPol_B (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Hints: contents = cellstr(get(hObject,'String')) returns pmPol_B contents as cell array
%        contents{get(hObject,'Value')} returns selected item from pmPol_B
EntryNumber = get( handles.pmPol_B,'Value' );
handles.S.Wb.polarization = EntryNumber-1;
guidata(hObject, handles);

% --- Executes during object creation, after setting all properties.
function pmPol_B_CreateFcn(hObject, eventdata, handles)
% hObject    handle to pmPol_B (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    empty - handles not created until after all CreateFcns called
% Hint: popupmenu controls usually have a white background on Windows.
%       See ISPC and COMPUTER.
if ispc && isequal(get(hObject,'BackgroundColor'), get(0,'defaultUicontrolBackgroundColor'))
    set(hObject,'BackgroundColor','white');
end


% ---> Executes on selection change in pmDir_B.
function pmDir_B_Callback(hObject, eventdata, handles)
% hObject    handle to pmDir_B (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Hints: contents = cellstr(get(hObject,'String')) returns pmDir_B contents as cell array
%        contents{get(hObject,'Value')} returns selected item from pmDir_B
EntryNumber = get( handles.pmDir_B,'Value' );
handles.S.Wb.theta = (EntryNumber-1)*pi;
guidata(hObject, handles);

% --- Executes during object creation, after setting all properties.
function pmDir_B_CreateFcn(hObject, eventdata, handles)
% hObject    handle to pmDir_B (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    empty - handles not created until after all CreateFcns called
% Hint: popupmenu controls usually have a white background on Windows.
%       See ISPC and COMPUTER.
if ispc && isequal(get(hObject,'BackgroundColor'), get(0,'defaultUicontrolBackgroundColor'))
    set(hObject,'BackgroundColor','white');
end


% ------------------------ Summing frames functions -----------------------

% ---> Executes on button press in pbSumFrames - calculates the sum of frames.
function pbSumFrames_Callback(hObject, eventdata, handles)
handles.nom = 1;
Frame = FrameRider(hObject,handles);
handles.sF = zeros( size( Frame ) ); % handle for summed frames

count_step = str2double( get(handles.edSumFrameStep,'string') );
wb = waitbar(0,'Processing');
if iscell( handles.f )
    Nom = size( handles.f, 2 );
    for ii = 1 : Nom
        waitbar(ii/Nom,wb,['Processing segment number ' num2str(ii) ' from ' num2str(Nom)]);
        path = [handles.dir handles.f{ii}];
        inf = aviinfo( path );
        for j = 1:count_step:inf.NumFrames
            handles.nom = j;
            Frame = FrameRider(hObject,handles);
            handles.sF = handles.sF + Frame;
        end
    end
elseif ischar( handles.f )
    path = [ handles.dir handles.f ];
    inf = aviinfo( path );
    for j = 1:count_step:inf.NumFrames-1
        waitbar(j/inf.NumFrames,wb,'Processing...');        
        handles.nom = j;
        Frame = FrameRider(hObject,handles);
        handles.sF = handles.sF + Frame;
    end
end
close(wb);  
guidata( hObject, handles );
handles = Draw( hObject, handles );

% --- Frames summation step edit value field
function edSumFrameStep_Callback(hObject, eventdata, handles)
    % hObject    handle to edSumFrameStep (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Hints: get(hObject,'String') returns contents of edSumFrameStep as text
%        str2double(get(hObject,'String')) returns contents of edSumFrameStep as a double

% --- Executes during object creation, after setting all properties.
function edSumFrameStep_CreateFcn(hObject, eventdata, handles)
% hObject    handle to edSumFrameStep (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    empty - handles not created until after all CreateFcns called
% Hint: edit controls usually have a white background on Windows.
%       See ISPC and COMPUTER.
if ispc && isequal(get(hObject,'BackgroundColor'), get(0,'defaultUicontrolBackgroundColor'))
    set(hObject,'BackgroundColor','white');
end

% ---> Executes on button press in chSumFrames - Show frames' sum checkbox.
function chSumFrames_Callback(hObject, eventdata, handles)
% hObject    handle to chSumFrames (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Hint: get(hObject,'Value') returns toggle state of chSumFrames
handles = Draw(hObject,handles);


% ------------------------ Viewfinder functions ---------------------------

% --->> Executes on button press in chSight - Viewfinder checkbox.
function chSight_Callback(hObject, eventdata, handles)
% hObject    handle to chSight (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)

handles = Draw(hObject,handles);
if get(hObject,'value')~=1 % if empty - initialize handles to Viewfinder lines and circles
            set(handles.hl(1),'xdata',[0,0],'ydata',[0,0]);
            set(handles.hl(2),'xdata',[0,0],'ydata',[0,0]);
            set(handles.hl(3),'xdata',[0,0],'ydata',[0,0]);
            set(handles.hl(4),'xdata',[0,0],'ydata',[0,0]);
            set(handles.hl(5),'xdata',[0,0],'ydata',[0,0]);
            set(handles.hl(6),'xdata',[0,0],'ydata',[0,0]);
            set(handles.hl(7),'xdata',[0,0],'ydata',[0,0]);
            set(handles.hl(8),'xdata',[0,0],'ydata',[0,0]);
            set(handles.hl(9),'xdata',[0,0],'ydata',[0,0]);
end


% --- Lens axis edit value field
function edlens_axis_Callback(hObject, eventdata, handles)
% hObject    handle to edlens_axis (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Hints: get(hObject,'String') returns contents of edlens_axis as text
%        str2double(get(hObject,'String')) returns contents of edlens_axis as a double
handles = Draw(hObject,handles);

% --- Executes during object creation, after setting all properties.
function edlens_axis_CreateFcn(hObject, eventdata, handles)
% hObject    handle to edlens_axis (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    empty - handles not created until after all CreateFcns called
% Hint: edit controls usually have a white background on Windows.
%       See ISPC and COMPUTER.
if ispc && isequal(get(hObject,'BackgroundColor'), get(0,'defaultUicontrolBackgroundColor'))
    set(hObject,'BackgroundColor','white');
end


% --- Viewport top/bottom edit value field
function edViewport_Callback(hObject, eventdata, handles)
% hObject    handle to edViewport (old:edCCD) (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Hints: get(hObject,'String') returns contents of edViewport (old:edCCD) as text
%        str2double(get(hObject,'String')) returns contents of edViewport (old:edCCD) as a double
handles = Draw(hObject,handles);

% --- Executes during object creation, after setting all properties.
function edViewport_CreateFcn(hObject, eventdata, handles)
% hObject    handle to edViewport (old:edCCD) (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    empty - handles not created until after all CreateFcns called
% Hint: edit controls usually have a white background on Windows.
%       See ISPC and COMPUTER.
if ispc && isequal(get(hObject,'BackgroundColor'), get(0,'defaultUicontrolBackgroundColor'))
    set(hObject,'BackgroundColor','white');
end


% --- Additional lines position edit value field
function edLineSh_Callback(hObject, eventdata, handles)
% hObject    handle to edLineSh (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Hints: get(hObject,'String') returns contents of edLineSh as text
%        str2double(get(hObject,'String')) returns contents of edLineSh as a double
handles = Draw(hObject,handles);

% --- Executes during object creation, after setting all properties.
function edLineSh_CreateFcn(hObject, eventdata, handles)
% hObject    handle to edLineSh (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    empty - handles not created until after all CreateFcns called
% Hint: edit controls usually have a white background on Windows.
%       See ISPC and COMPUTER.
if ispc && isequal(get(hObject,'BackgroundColor'), get(0,'defaultUicontrolBackgroundColor'))
    set(hObject,'BackgroundColor','white');
end


% -------------------- Movie manipulation functions -----------------------

% ---> Executes on "Current frame" slider movement.
function slFrames_Callback(hObject, eventdata, handles)
% hObject    handle to slFrames (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Hints: get(hObject,'Value') returns position of slider
%        get(hObject,'Min') and get(hObject,'Max') to determine range of slider
    handles.nom  = round(get(handles.slFrames,'value')); % current frame number
    set(handles.upFrames,'title',num2str(handles.nom));
    Frame = FrameRider(hObject,handles);
    handles.cF = Frame;
    guidata(hObject, handles);
    handles = Draw(hObject,handles);
    S = sprintf('Current frame: %d; Total number of frame %d',handles.nom, handles.N_frames);
        set(handles.upFrames,'Title',S);

% --- Executes during object creation, after setting all properties.
function slFrames_CreateFcn(hObject, eventdata, handles)
% hObject    handle to slFrames (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    empty - handles not created until after all CreateFcns called

% Hint: slider controls usually have a light gray background.
if isequal(get(hObject,'BackgroundColor'), get(0,'defaultUicontrolBackgroundColor'))
    set(hObject,'BackgroundColor',[.9 .9 .9]);
end


% ---> Executes on selection change in pmPart - movie part.
function pmPart_Callback(hObject, eventdata, handles)
% hObject    handle to pmPart (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Hints: contents = get(hObject,'String') returns pmPart contents as cell array
%        contents{get(hObject,'Value')} returns selected item from pmPart
    vel = get(handles.pmPart,'value');
    handles.fn = [handles.dir handles.f{vel}];
    inf = aviinfo(handles.fn);
    set(handles.slFrames,'max',inf.NumFrames,'min',1,'value',1,...
        'sliderstep',[1/inf.NumFrames 10/inf.NumFrames]);
    handles.nom = 1;
    Frame = FrameRider(hObject,handles);
    handles.cF = Frame;
    handles = Draw(hObject,handles);
    S = sprintf('Current frame: %d; Total number of frame %d',handles.nom, handles.N_frames);
    set(handles.upFrames,'Title',S);
    guidata(hObject,handles);

% --- Executes during object creation, after setting all properties.
function pmPart_CreateFcn(hObject, eventdata, handles)
% hObject    handle to pmPart (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    empty - handles not created until after all CreateFcns called
% Hint: popupmenu controls usually have a white background on Windows.
%       See ISPC and COMPUTER.
if ispc && isequal(get(hObject,'BackgroundColor'), get(0,'defaultUicontrolBackgroundColor'))
    set(hObject,'BackgroundColor','white');
end


% ----------------- Parameters Load/Save and Mask functions ---------------

% --->> Executes on button press in pbLoadParam - Load parameters.
function pbLoadParam_Callback(hObject, eventdata, handles)
% hObject    handle to pbLoadParam (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
try
Save = evalin('base','Save');
catch 
    h = errordlg('Load Parameters into Workspace','Workspace Error'); uiwait(h);
    return
end
try
% loading checkbox structure
    set(handles.chR,'value',Save.chR_value);
    set(handles.chG,'value',Save.chG_value);
    set(handles.chB,'value',Save.chB_value);  
    set(handles.chSight,'value',Save.chSight);
    set(handles.chAdjust,'value',Save.chAdjust);
% Loading lambda edit boxes
    set(handles.edR,'string',Save.edR);
    set(handles.edG,'string',Save.edG);
    set(handles.edB,'string',Save.edB);
% Loading Viewfinder parameters
    set(handles.edlens_axis,'string',Save.lens_axis);
    set(handles.edViewport,'string',Save.edViewport);
% Loading frame step and Adjust box    
    set(handles.edAdjust,'string',Save.edAdjust);
    set(handles.edSumFrameStep,'string',Save.edSumFrameStep);
    set(handles.edFrameStep,'string',Save.edFrameStep);

% Loading angles, masks and Theta structure   
if get(handles.chR,'value')
    handles.BWR = Save.BWR; % masks --
    handles.BackgroundMaskR = Save.BackgroundMaskR; % background masks
    handles.R_position = Save.R_position; % border of masks --
    handles.BackgroundMask_positionR = Save.BackgroundMask_positionR;
    handles.ICR = Save.ICR; % Correction matrices
    handles.THETA_R = Save.THETA_R; % Angles matrix    
end
if get(handles.chG,'value')
    handles.BWG = Save.BWG;
    handles.BackgroundMaskG = Save.BackgroundMaskG; % background masks
    handles.G_position = Save.G_position;
    handles.BackgroundMask_positionG = Save.BackgroundMask_positionG;
    handles.ICG = Save.ICG;
    handles.THETA_G = Save.THETA_G;
end
if get(handles.chB,'value')
    handles.BWB = Save.BWB;
    handles.BackgroundMaskB = Save.BackgroundMaskB; % background masks
    handles.B_position = Save.B_position;
    handles.BackgroundMask_positionB = Save.BackgroundMask_positionB;
    handles.ICB = Save.ICB;
    handles.THETA_B = Save.THETA_B;
end
catch
 h = errordlg('Some element of "Save" structure is missing','Workspace Error'); uiwait(h);
    return
end    
    handles = Draw(hObject,handles);


% --->> Executes on button press in pbSaveParam Save parameters.
function pbSaveParam_Callback(hObject, eventdata, handles)
% hObject    handle to pbSaveParam (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
 
% Saving checkbox structure
    Save.chR_value = get(handles.chR,'value');
    Save.chG_value = get(handles.chG,'value');
    Save.chB_value = get(handles.chB,'value');
    Save.chAdjust  = get(handles.chAdjust,'value');
    Save.chSight   = get(handles.chSight,'value');
% Saving lambda edit boxes
    Save.edR = get(handles.edR,'string');
    Save.edG = get(handles.edG,'string');
    Save.edB = get(handles.edB,'string');
% Saving lines and circle position paramiters
    Save.lens_axis    = get(handles.edlens_axis,'string');
    Save.edViewport = get(handles.edViewport,'string');
% Saving Frame step and Adjust box
    Save.edAdjust = get(handles.edAdjust,'string');
    Save.edSumFrameStep = get(handles.edSumFrameStep,'string');
    Save.edFrameStep = get(handles.edFrameStep,'string');
% Saving angles and masks
if get(handles.chR,'value')
    Save.BWR = handles.BWR; %  main masks
    Save.BackgroundMaskR = handles.BackgroundMaskR; % background masks
    Save.R_position = handles.R_position; %  border of masks
    Save.BackgroundMask_positionR = handles.BackgroundMask_positionR;
    Save.ICR = handles.ICR; % correction matrices
    Save.THETA_R = handles.THETA_R; % Angles matrix
%     Save.PHI_R   = handles.PHI_R;
end
if get(handles.chG,'value')
    Save.BWG = handles.BWG;
    Save.BackgroundMaskG = handles.BackgroundMaskG;
    Save.G_position = handles.G_position;
    Save.BackgroundMask_positionG = handles.BackgroundMask_positionG;
    Save.ICG = handles.ICG;
    Save.THETA_G = handles.THETA_G;
%     Save.PHI_G   = handles.PHI_G;
end
if get(handles.chB,'value') 
    Save.BWB = handles.BWB;
    Save.BackgroundMaskB = handles.BackgroundMaskB;
    Save.B_position = handles.B_position;
    Save.BackgroundMask_positionB = handles.BackgroundMask_positionB;
    Save.ICB = handles.ICB;
    Save.THETA_B = handles.THETA_B;
%     Save.PHI_B   = handles.PHI_B;
end
% handles.dir;
savePath = [ handles.dir handles.f(1,1:end-4) 'Params.mat'];
    if exist(savePath)
    % File exist!
       button = questdlg('File already exists!','Warning!!!','Rewrite','NO','Cancel','Cancel');
       switch button
           case 'Rewrite'
               save(savePath,'Save');
               sprintf('Parameters has been saved to:\n %s',savePath)
           case 'NO'
             [file,path] = uiputfile([handles.f(1,1:end-4) 'Params_1.mat'],'Save file name', savePath);  
             if file == 0
                 return;
             end;
               savePath =[path,file];
               save(savePath,'Save');
               sprintf('Parameters has been saved to the directory:\n %s',savePath)
           otherwise
           
       end
    else
    % File dose not exist.
        save(savePath,'Save');
        sprintf('Parameters has been saved to :\n %s',savePath)
    end
    assignin('base','Save',Save);


% ---> Executes on button press in pbEditMask - Set/Edit masks.
function pbEditMask_Callback(hObject, eventdata, handles)
% hObject    handle to pbEditMask (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)

if get(handles.chSumFrames,'value') % get sum frames
        if ~isempty(handles.sF)
           temp = handles.sF;
        else
            % if there isn't sum of frame, then draws current frame instead
            h = errordlg('Sum of Frames not found','Sum Error'); uiwait(h);
            temp = handles.cF;
            set(handles.chSumFrames,'value',0);
        end
    else
        % get current frame
        temp = handles.cF;
end
Frame =  zeros(size(temp));

if get(handles.chR,'value') % mask for red channel
    % Prepearing image
    Frame(:,:,1)=temp(:,:,1) ./ max(max(temp(:,:,1))) ;
    hf = imtool( Frame(:,:,1) ); % handle for mask creator
    set(hf,'name','Set Mask for Red channel!');
    ha = get(hf,'CurrentAxes');
    hold(ha,'on');
    plot(ha,get(handles.hl(1),'xdata'),...
        get(handles.hl(1),'ydata'),'r');
    % Start to drawing matrix
    if isempty(handles.R_position)
        h = impoly(ha); % Create draggable, resizable polygon
    else
        h = impoly(ha,handles.R_position); % Display draggable, resizable polygon
    end
    position = wait(h); % when finished, the coordinates of the mask are returned in a two-column matrix
    delete(hf);
    Bw1 = roipoly(temp(:,:,1),[position(:,1).' position(1,1)],[position(:,2).' position(1,2)]); % logical 480x640 matrix; first point added/repeated to make shure that the polygon is closed
    % mask from aperture
    Bw2 = roipoly(temp(:,:,1),get(handles.hl(1),'xdata'),get(handles.hl(1),'ydata'));
    % compound of masks  for red channel
    handles.BWR = Bw1.*Bw2; % logical 480x640 matrix
    handles.R_position = position; %  handles for coordinates of mask
    guidata(hObject,handles);
end

if get(handles.chG,'value') % mask for green channel
    % Prepearing image
    Frame(:,:,2)=temp(:,:,2) ./ max(max(temp(:,:,2)));
    hf = imtool( Frame(:,:,2) );
    set(hf,'name','Set Mask for Green channel!');
    ha = get(hf,'CurrentAxes');
    hold(ha,'on');
    plot(ha,get(handles.hl(4),'xdata'),...
        get(handles.hl(4),'ydata'),'g');
    % Start to drawing matrix
    if isempty(handles.G_position)
        h = impoly(ha);
    else
        h = impoly(ha,handles.G_position); % Create draggable, resizable polygon
    end
    position = wait(h);
    delete(hf);
    Bw1 = roipoly(temp(:,:,2),[position(:,1).' position(1,1)],[position(:,2).' position(1,2)]);
    % mask from aperture
    Bw2 = roipoly(temp(:,:,2),get(handles.hl(4),'xdata'),get(handles.hl(4),'ydata'));
    % compound of masks  for green channel
    handles.BWG = Bw1.*Bw2;
    handles.G_position = position; % coord handles for mascksinates of mask
    guidata(hObject,handles);
end

if get(handles.chB,'value') % mask for blue channel
    % Prepearing image
    Frame(:,:,3)=temp(:,:,3) ./ max(max(temp(:,:,3)));
    hf = imtool( Frame(:,:,3) );
    set(hf,'name','Set Mask for Blue channel!');
    ha = get(hf,'CurrentAxes');
    hold(ha,'on');
    plot(ha,get(handles.hl(7),'xdata'),...
        get(handles.hl(7),'ydata'),'b');
    % Start to drawing matrix
    if isempty(handles.B_position)
        h = impoly(ha);
    else
        h = impoly(ha,handles.B_position); % Create draggable, resizable polygon
    end
    position = wait(h);
    delete(hf);
    Bw1 = roipoly(temp(:,:,3),[position(:,1).' position(1,1)],[position(:,2).' position(1,2)]);
    % mask from aperture
    Bw2 = roipoly(temp(:,:,3),get(handles.hl(7),'xdata'),get(handles.hl(7),'ydata'));
    % compound of masks  for blue channel
    handles.BWB = Bw1.*Bw2;
    handles.B_position = position; % coord handles for mascksinates of mask
    guidata(hObject,handles);
end
% ----------------- masks for background -------------------
% Prepearing image
if get(handles.chR,'value') % mask for red channel background
    Frame(:,:,1)=temp(:,:,1);% ./ max(max(temp(:,:,1))) .* 10;
    hf = imtool( Frame(:,:,1),[min(min(Frame(:,:,1))),max(max(Frame(:,:,1)))] ); % starts additional imtool window for mask handling
    %hf = imshow( handles.cF );
    set(hf,'name','Set Mask for red background!');
    ha = get(hf,'CurrentAxes');
    hold(ha,'on');
    plot(ha,get(handles.hl(1),'xdata'),... % aperture lines
        get(handles.hl(1),'ydata'),'r');
    plot(ha,get(handles.hl(4),'xdata'),...
        get(handles.hl(4),'ydata'),'g');
    plot(ha,get(handles.hl(7),'xdata'),...
        get(handles.hl(7),'ydata'),'b');
    % Start drawing matrix
    if isempty(handles.BackgroundMask_positionR)
        h = impoly(ha);
    else
        h = impoly(ha,handles.BackgroundMask_positionR); % Create draggable, resizable polygon
    end
    position = wait(h);
    delete(hf);
    Bw1 = roipoly(temp(:,:,1),[position(:,1).' position(1,1)],[position(:,2).' position(1,2)]); % mask from the polygon
    % masks from all 3 color apertures - in case ther is a cross-talk
    Bw2 = roipoly(temp(:,:,1),get(handles.hl(1),'xdata'),get(handles.hl(1),'ydata'));
    Bw3 = roipoly(temp(:,:,1),get(handles.hl(4),'xdata'),get(handles.hl(4),'ydata'));
    Bw4 = roipoly(temp(:,:,1),get(handles.hl(7),'xdata'),get(handles.hl(7),'ydata'));
    % compound of mask for the red channel
    handles.BackgroundMaskR = int8( Bw1 .* ~Bw2 .* ~Bw3 .* ~Bw4 ); % must be outside all the apertures
    handles.BackgroundMask_positionR = position; % coord handles for mascksinates of mask
    guidata(hObject,handles);
end
    %
if get(handles.chG,'value') % mask for green channel background
    Frame(:,:,2)=temp(:,:,2);% ./ max(max(temp(:,:,2))) .* 10;
    hf = imtool( Frame(:,:,2),[min(min(Frame(:,:,2))),max(max(Frame(:,:,2)))] );
    set(hf,'name','Set Mask for green background!');
    ha = get(hf,'CurrentAxes');
    hold(ha,'on');
    plot(ha,get(handles.hl(1),'xdata'),...
        get(handles.hl(1),'ydata'),'r');
    plot(ha,get(handles.hl(4),'xdata'),...
        get(handles.hl(4),'ydata'),'g');
    plot(ha,get(handles.hl(7),'xdata'),...
        get(handles.hl(7),'ydata'),'b');
    % Start drawing matrix
    if isempty(handles.BackgroundMask_positionG)
        h = impoly(ha);
    else
        h = impoly(ha,handles.BackgroundMask_positionG); % Create draggable, resizable polygon
    end
    position = wait(h);
    delete(hf);
    Bw1 = roipoly(temp(:,:,2),[position(:,1).' position(1,1)],[position(:,2).' position(1,2)]);
    % masks from all 3 color apertures - in case ther is a cross-talk
    Bw2 = roipoly(temp(:,:,2),get(handles.hl(1),'xdata'),get(handles.hl(1),'ydata'));
    Bw3 = roipoly(temp(:,:,2),get(handles.hl(4),'xdata'),get(handles.hl(4),'ydata'));
    Bw4 = roipoly(temp(:,:,2),get(handles.hl(7),'xdata'),get(handles.hl(7),'ydata'));
    handles.BackgroundMaskG = int8( Bw1 .* ~Bw2 .* ~Bw3 .* ~Bw4 );  % compound of masks  for green channel must be outside all the apertures
    handles.BackgroundMask_positionG = position; % coord handles for mascksinates of mask
    guidata(hObject,handles);
end
    %
if get(handles.chB,'value') % mask for blue channel background
    Frame(:,:,3)=temp(:,:,3);% ./ max(max(temp(:,:,3))) .* 10;
    hf = imtool( Frame(:,:,3),[min(min(Frame(:,:,3))),max(max(Frame(:,:,3)))] );
    set(hf,'name','Set Mask for blue background!');
    ha = get(hf,'CurrentAxes');
    hold(ha,'on');
    plot(ha,get(handles.hl(1),'xdata'),...
        get(handles.hl(1),'ydata'),'r');
    plot(ha,get(handles.hl(4),'xdata'),...
        get(handles.hl(4),'ydata'),'g');
    plot(ha,get(handles.hl(7),'xdata'),...
        get(handles.hl(7),'ydata'),'b');
    % Start drawing matrix
    if isempty(handles.BackgroundMask_positionB)
        h = impoly(ha);
    else
        h = impoly(ha,handles.BackgroundMask_positionB); % Create draggable, resizable polygon
    end
    position = wait(h);
    delete(hf);
    Bw1 = roipoly(temp(:,:,3),[position(:,1).' position(1,1)],[position(:,2).' position(1,2)]);
    % masks from all 3 color apertures - in case ther is a cross-talk
    Bw2 = roipoly(temp(:,:,3),get(handles.hl(1),'xdata'),get(handles.hl(1),'ydata'));
    Bw3 = roipoly(temp(:,:,3),get(handles.hl(4),'xdata'),get(handles.hl(4),'ydata'));
    Bw4 = roipoly(temp(:,:,3),get(handles.hl(7),'xdata'),get(handles.hl(7),'ydata'));
    handles.BackgroundMaskB = int8( Bw1 .* ~Bw2 .* ~Bw3 .* ~Bw4 ); % compound of masks  for blue channel must be outside all the apertures
    handles.BackgroundMask_positionB = position; % coord handles for mascksinates of mask
    guidata(hObject,handles);
end


%---------------------------- Output functions ----------------------------

% --->> Executes on button press in pbIntensCalc.
function pbIntensCalc_Callback(hObject, eventdata, handles)
% hObject    handle to pbIntensCalc (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)

% calculation of I(theta, t) within the given masks

handles.NP = 700; % Number of angle points
step=single(64);
ipR=zeros(0,'int32'); % indices of pixels within the mask
ipG=zeros(0,'int32');
ipB=zeros(0,'int32');
ICR_N=zeros(0,'single'); % IC* values within the mask
ICG_N=zeros(0,'single');
ICB_N=zeros(0,'single');
I_S_R=zeros(0,'int32'); % the sorting index matrix from the angle (Theta) sorting
I_S_G=zeros(0,'int32');
I_S_B=zeros(0,'int32');
ThetaR_S=zeros(1,'single'); % sorted angles from within the mask
ThetaG_S=zeros(1,'single');
ThetaB_S=zeros(1,'single');

% Movie length estimation  
 count_step = str2double( get(handles.edFrameStep,'string'));
 handles.N_frames = 0;
if iscell( handles.f ) % In case of multi select function is enabled
    Nom = size( handles.f, 2 );
    for ii = 1 : Nom  % Number of movie parts
        path = [handles.dir handles.f{ii}];
        inf = aviinfo( path );
%    we should remember that quality of the last frame is not good     
        handles.N_frames = handles.N_frames + length(1:count_step:inf.NumFrames-1);
    end
elseif ischar( handles.f ) % a single file is chosen
    path = [ handles.dir handles.f ];
    inf = aviinfo( path );
%     handles.N_frames = length(1:count_step:inf.NumFrames-1); 
     if inf.NumFrames <= inf.FileSize/(handles.S.CCDPW*handles.S.CCDPH*2+8)
            handles.N_frames = inf.NumFrames; % total number of frames
        else
            handles.N_frames = double(int32((inf.FileSize-64564)/(handles.S.CCDPW*handles.S.CCDPH*2+8))-2);
     end
%      handles.N_frames = 120000; % ~max due to array sizes
end

% According to chosen color (wavelength) checkbox:
 
if get(handles.chR,'value')
    ipR = find(handles.BWR'); % Searching for a good pixels related to the mask - pixels within the mask - indices (vector) of 640x480 matrix
    ThR=handles.THETA_R'; % matrix transposition
    ThetaR = 180*ThR(ipR)/pi;  % Only angles within the mask - now a vector in degrees; There is a problem with beam direction.
                                            % We have to add 90 degree or 270 according to beam direction.
    [ThetaR_S,I_S_R] = sort(ThetaR);        % It is better to work with sorted ( ordered ) data "_S"; I_S_* is the sorting index vector
    I_S_R=single(I_S_R);
    
% Reduction of the number of points to handles.NP within the mask   
    I_Red = single(zeros( handles.N_frames, handles.NP )); % Creation of empty matrix for intensity recording
    nThetaR = single(zeros( 1,handles.NP ));          % Angles vector declaration
    icr=handles.ICR'; % matrix transposition
    ICR_N = icr(ipR);                 % only IC* values from withn the mask
%     Lvl1ValR=min(min(ICR_N));
    %ICR_N=ICR_N-(Lvl1ValR-1);
%     ICR_N=ICR_N./Lvl1ValR;
    %ICR_N = ICR_N./max(ICR_N(:));             % Normalised intensity correction vector
    
end
if get(handles.chG,'value')
    ipG = find(handles.BWG');
    ThG=handles.THETA_G';   % vector transposition
    ThetaG = 180*ThG(ipG)/pi;          % There is a problem with beam direction.
                                                   % We have to add 90 degree or 270 according to beam direction.
    [ThetaG_S,I_S_G] = sort(ThetaG);               % It is better to work with sorted ( ordered ) data
    I_S_G=single(I_S_G);
   
% Reduction of the number of points to handles.NP within the mask  
    I_Green = zeros(handles.N_frames,handles.NP);   % Creation of empty matrix for intensity recording
    nThetaG = single(zeros( 1,handles.NP )); 
    icg=handles.ICG'; % matrix transposition
    ICG_N = icg(ipG);
%     Lvl1ValG=min(min(ICG_N));
    %ICG_N=ICG_N-(Lvl1ValG-1);
%     ICG_N=ICG_N./Lvl1ValG;
    %ICG_N = ICG_N./max(ICG_N(:));                  % Normalised intensity correction vector
    
end
if get(handles.chB,'value')
    ipB = find(handles.BWB');
    ThB=handles.THETA_B';   % vector transposition
    ThetaB = 180*ThB(ipB)/pi;  % There is a problem with beam direction.
                                           % We have to add 90 degree or 270 according to beam direction.
    [ThetaB_S,I_S_B] = sort(ThetaB);               % It is better to work with sorted ( ordered ) data
    I_S_B=single(I_S_B);

% Reduction of the number of points to handles.NP within the mask
    I_Blue = zeros(handles.N_frames,handles.NP); % Creation of empty matrix for intensity recording  
    nThetaB = single(zeros( 1,handles.NP ));
    icb=handles.ICB'; % matrix transposition
    ICB_N = icb( ipB );
%     Lvl1ValB=min(min(ICB_N));
    %ICB_N=ICB_N-(Lvl1ValB-1);
%     ICB_N=ICB_N./Lvl1ValB;
    %ICB_N = ICB_N./max( ICB_N(:) ); 
                                        
end

% 
% Calculation on GPU with IntensCalc function - see: IntensCalc.txt
% 
% Preparing to read the data from the move file

if iscell( handles.f ) % In case of multi select function is enabled
    Nom = size( handles.f, 2 );
wb_s = 'Time estimation...';
wb = waitbar( 0, wb_s );    
ite=0;
ats=tic;
    for ii = 1 : Nom  % Number of movie parts
        waitbar(ii/Nom,wb,wb_s);
        tts=tic;
        path = [handles.dir handles.f{ii}];
        inf = aviinfo( path );
        
        %handles.fn=handles.f{ii};
        handles.fn=path;
        itb=ite+1; % beginning of input
        ite=ite+inf.NumFrames; % end of input
        handles.Prev=16;
        %I_RedM=zeros(700,inf.NumFrames,'single');
%[I_Red,I_Green,I_Blue,prevF,prevR,prevRC,prevRS]=IntensCalc(handles,int32(count_step),int32(inf.NumFrames),int32(ipR),int32(ipG),int32(ipB),ICR_N,ICG_N,ICB_N,int32(I_S_R),int32(I_S_G),int32(I_S_B));
[I_RedM,I_GreenM,I_BlueM]=IntensCalc(handles,int32(count_step),int32(inf.NumFrames),int32(ipR),int32(ipG),int32(ipB),ICR_N,ICG_N,ICB_N,int32(I_S_R),int32(I_S_G),int32(I_S_B));
	I_Red(itb:ite,:)=I_RedM'; % fills the I_* matrix with all the frames
    I_Green(itb:ite,:)=I_GreenM';
    I_Blue(itb:ite,:)=I_BlueM';
    nThetaR(:)=ThetaR_S(int32(linspace(1,length(ThetaR_S),700))); % chooses 700 evenly spaced elements of Theta*_S (sorted and from within the mask)
    nThetaG(:)=ThetaG_S(int32(linspace(1,length(ThetaG_S),700)));
    nThetaB(:)=ThetaB_S(int32(linspace(1,length(ThetaB_S),700)));       
       
        tt=toc(tts);       
wb_s = sprintf('Processing segment number %1.0f from %1.0f \n Remaining time: %s .',ii,Nom,datestr(datenum(0,0,0,0,0,(tt*(Nom-ii))),'HH:MM:SS'));
    end
toc(ats)
close(wb);     
elseif ischar( handles.f ) % a single file is chosen
     path  = [ handles.dir handles.f ];
     
tic;
%      if inf.NumFrames <= inf.FileSize/(handles.S.CCDPW*handles.S.CCDPH*2+8)
%             handles.N_frames = inf.NumFrames; % total number of frames
%         else
%             handles.N_frames = double(int32((inf.FileSize-64564)/(handles.S.CCDPW*handles.S.CCDPH*2+8))-2);
%      end
handles.Prev=1; % frame number for preview
handles.SubBg=1;% whether the background is subtracted
% ip* - indices of pixels within the mask, IC*_N - IC* values within the mask, I_S_* - sorting index vector for Theta* angle
%[I_RedM,I_GreenM,I_BlueM,prevF,prevR,prevRC,prevRS]=IntensCalc(handles,int32(count_step),int32(handles.N_frames),int32(ipR),int32(ipG),int32(ipB),ICR_N,ICG_N,ICB_N,int32(I_S_R),int32(I_S_G),int32(I_S_B));
[I_RedM,I_GreenM,I_BlueM]=IntensCalc(handles,int32(count_step),int32(handles.N_frames),int32(ipR),int32(ipG),int32(ipB),ICR_N,ICG_N,ICB_N,int32(I_S_R),int32(I_S_G),int32(I_S_B));
    I_Red=I_RedM';
    I_Green=I_GreenM';
    I_Blue=I_BlueM';     
    nThetaR(:)=ThetaR_S(int32(linspace(1,length(ThetaR_S),700)));
    nThetaG(:)=ThetaG_S(int32(linspace(1,length(ThetaG_S),700)));
    nThetaB(:)=ThetaB_S(int32(linspace(1,length(ThetaB_S),700)));
toc      
end

% --> sending main results to Workspace
         assignin('base','I_R',I_Red);
         assignin('base','ThetaR',nThetaR);

         assignin('base','I_G',I_Green);
         assignin('base','ThetaG',nThetaG);

         assignin('base','I_B',I_Blue);
         assignin('base','ThetaB',nThetaB);

   guidata(hObject,handles);
    
% --- Frame step for processing edit value field
function edFrameStep_Callback(hObject, eventdata, handles)
% hObject    handle to edFrameStep (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
% Hints: get(hObject,'String') returns contents of edFrameStep as text
%        str2double(get(hObject,'String')) returns contents of edFrameStep as a double

% --- Executes during object creation, after setting all properties.
function edFrameStep_CreateFcn(hObject, eventdata, handles)
% hObject    handle to edFrameStep (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    empty - handles not created until after all CreateFcns called
% Hint: edit controls usually have a white background on Windows.
%       See ISPC and COMPUTER.
if ispc && isequal(get(hObject,'BackgroundColor'), get(0,'defaultUicontrolBackgroundColor'))
    set(hObject,'BackgroundColor','white');
end


% ---> Executes on button press in pb_MRfin - calls the external MRFin project.
function pb_MRfin_Callback(hObject, eventdata, handles)
% hObject    handle to pb_MRfin (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
%
% MRFin is maintained separately from PikeReader. If it is installed and
% available on the MATLAB path, the button launches it. Otherwise PikeReader
% remains fully usable and displays an informational warning.
if exist('MRfin','file') == 2
    pbSaveParam_Callback(hObject, eventdata, handles);
    MRfin;
else
    warndlg({ ...
        'MRFin is maintained as a separate project and is not included with PikeReader.'; ...
        'Install MRFin and add its directory to the MATLAB path to use this function.'}, ...
        'MRFin not found');
end


% ----------------------- Menu functions ----------------------------

% ---> Executes on button press in pbLoad: "Load avi" menu - pbLoad_Callback - reads *.avi movie
function pbLoad_Callback(hObject, eventdata, handles)
[handles.f,handles.dir] = uigetfile( {'*.avi';'*.*'},'Load files','F:\','MultiSelect','on' );
% the movie name is displayed in the panel
    if ischar( handles.f )
        set( handles.up1, 'title', handles.f );
        handles.avi_title = handles.f;
        handles.fn = [handles.dir handles.f];
        inf = aviinfo(handles.fn);
        if inf.NumFrames <= inf.FileSize/(handles.S.CCDPW*handles.S.CCDPH*2+8)
            handles.N_frames = inf.NumFrames; % total number of frames
        else
            handles.N_frames = double(int32((inf.FileSize-64564)/(handles.S.CCDPW*handles.S.CCDPH*2+8))-2);
        end
        set(handles.slFrames,'max',handles.N_frames,'min',1,'value',1,...
            'sliderstep',[1/handles.N_frames 10/handles.N_frames],'enable','on');
        S = sprintf('Current frame: %d; Total number of frame %d',1, handles.N_frames);
        set(handles.upFrames,'Title',S);
        set(handles.pmPart,'string','1')
    elseif iscell( handles.f )
        s = sprintf('%s in %3.1f parts',handles.f{1},size(handles.f,2) );
        set( handles.up1,'title',s );

         handles.N_frames =0;
         for j = 1:length(handles.f)
             handles.fn = [handles.dir handles.f{j}];
             inf = aviinfo(handles.fn);
             handles.N_frames = handles.N_frames + inf.NumFrames; % total number of frames
         end
            handles.fn = [handles.dir handles.f{1}];
            inf = aviinfo(handles.fn);
            set(handles.slFrames,'max',inf.NumFrames,'min',1,'value',1,...
            'sliderstep',[1/inf.NumFrames 10/inf.NumFrames],'enable','on');
        S = sprintf('Current frame: %d; Total number of frame %d',1, handles.N_frames);
        set(handles.upFrames,'Title',S);
        set(handles.pmPart,'string',num2str( (1:length(handles.f))' ));
    elseif handles.f == 0
        set( handles.up1,'title','No files...' );
        set(handles.slFrames,'enable','off');
        S = sprintf('Current frame: %d; Total number of frame %d',0, 0);
        set(handles.upFrames,'Title',S);
        return
    end
handles.nom = 1;
Frame = FrameRider(hObject,handles);
handles.cF = Frame;
guidata(hObject,handles);
handles = Draw(hObject,handles);


function mu_Tools_Callback(hObject, eventdata, handles)
% hObject    handle to mu_Tools (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)


% ---> Image contrast menu
function muIntCon_Callback(hObject, eventdata, handles)
% hObject    handle to muIntCon (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
    if get(handles.chR,'value')
        Frame = handles.cF(:,:,1);
        s='Red Frame';
         hf = imtool(Frame);
    title(s);
    figure;
    mesh(Frame);
    title(s);
    end
    if get(handles.chG,'value')
        Frame = handles.cF(:,:,2);
        s='Green Frame';
         hf = imtool(Frame);
    title(s);
    figure;
    mesh(Frame);
    title(s);
    end
    if get(handles.chB,'value')
        Frame = handles.cF(:,:,3);
        s='Blue Frame';
         hf = imtool(Frame);
    title(s);
    figure;
    mesh(Frame);
    title(s);
    end
 
    
% ---> Image crossection menu <-- TODO
function muCros_Callback(hObject, eventdata, handles)
% hObject    handle to muCros (see GCBO)
% eventdata  reserved - to be defined in a future version of MATLAB
% handles    structure with handles and user data (see GUIDATA)
