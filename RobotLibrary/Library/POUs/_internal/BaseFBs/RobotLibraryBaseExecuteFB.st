FUNCTION_BLOCK RobotLibraryBaseExecuteFB EXTENDS RobotLibraryBaseFB
// ------------------------------------------------------------------------- 
//  SRCI Robot Library                                                
// ------------------------------------------------------------------------- 
//                                                                           
//  Object:      RobotLibraryBaseFB                                       
//  Author:      Thorsten Brach                                                
//  Date:        2024-08-11
//
//  Description:                                              
//   
//                                                                           
//  Copyright: 
//    (C) 2024 Thorsten Brach. All rights reserved                                                                                                                                            
//             Licensed under the MIT License.
//                                                                           
//  Disclaimer:                                                                           
//    This project is provided without any guarantee and can be used for   
//    private and commercial purposes. Any use is at the user’s 
//    own risk and responsibility.
//
// -------------------------------------------------------------------------
VAR_INPUT
  /// Start of the command at the rising edge
  Execute         : BOOL;
END_VAR
VAR_OUTPUT
  /// The command has been completed successfully
  Done            : BOOL;
  /// FB is being processed
  Busy            : BOOL;
  /// Command is transferred and confirmed by the RC
//  CommandBuffered : BOOL;  
END_VAR


VAR
  /// Rising edge for execute
  {attribute 'hide'}
 _execute_R       : R_TRIG;
  /// Falling edge for execute
  {attribute 'hide'}
 _execute_F       : F_TRIG;
END_VAR
            
          
VAR
  _executeIn : BOOL;
  _executeHold : BOOL;
END_VAR
VAR
  /// ST-FIX F104: rising edge of the Execute input (also while Busy)
  _executeRestart_R : R_TRIG;
END_VAR
VAR
  /// ST-FIX F189: the block has the input ProcessingMode (execution context is checked)
  _ctxUsed                 : BOOL;
  /// ST-FIX F189: input ProcessingMode in this cycle
  _ctxActualProcessingMode : ProcessingMode;
  /// ST-FIX F189: input SequenceFlag in this cycle
  _ctxActualSequenceFlag   : SequenceFlag;
  /// ST-FIX F189: ProcessingMode of the running command
  _ctxProcessingMode       : ProcessingMode;
  /// ST-FIX F189: SequenceFlag of the running command
  _ctxSequenceFlag         : SequenceFlag;
  /// ST-FIX F189: execution context of the running command stored
  _ctxStored               : BOOL;
  /// ST-FIX F189: ProcessingMode / SequenceFlag differ from the running command
  _ctxChanged              : BOOL;
  /// ST-FIX F189: the running command is continuous
  _ctxContinuous           : BOOL;
  /// ST-FIX F189: the running command is trigger related
  _ctxTrigger              : BOOL;
  /// ST-FIX F189: a parameter of ParCmd changed since the start or the last rising edge of Execute
  _ctxParChanged           : BOOL;
  /// ST-FIX F189: InfoID 16#6650 shown for the running command
  _ctxInfoShown            : BOOL;
END_VAR

  // ST-FIX F50: a falling edge of Execute must not cancel the command (spec 5.5.x "Output
  // status"): Execute is held internally while Busy; Done/Error/CommandAborted of a command
  // whose Execute is already FALSE are shown for one cycle, then the block resets
  _executeIn := Execute;
  // ST-FIX F104: rising edge of the Execute input also while Busy (Execute is held, F50)
  _executeRestart_R(CLK := Execute);
  Execute     := Execute OR _executeHold;
  SUPER^(AxesGroup := AxesGroup);
  _executeHold := Busy;
  Execute      := _executeIn;

END_FUNCTION_BLOCK

// Base implementation must be called ! 
METHOD PROTECTED OnCall
VAR_IN_OUT
  /// Robot assignment of function
  AxesGroup         : AxesGroup; 
END_VAR

VAR
  /// internal return value
 _retVal : DINT;
END_VAR

  SUPER^.OnCall(AxesGroup := AxesGroup);
  
  // building rising and falling edges
  _execute_R( CLK := Execute);
  _execute_F( CLK := Execute);
  
  
  // Check command execution is allowed ?
  IF ((     Execute                                ) AND
      ( NOT AxesGroup.State.CMDsEnabled            ) AND
      ( NOT Error                                ) AND // ST-FIX F190: keep 16#8617 of a running command
      (     MyType <> 'MC_ExchangeConfigurationFB' ) AND // is part of init sequence
      (     MyType <> 'MC_ReadMessagesFB'          ) AND // is part of init sequence
      (     MyType <> 'MC_ReadRobotDataFB'         ))    // is part of init sequence
  THEN
    SetError( ErrorID := RobotLibraryErrorIdEnum.ERR_COMMANDS_NOT_ENABLED, Overwrite := TRUE );
    Error   := TRUE;
    Busy    := FALSE;
  END_IF
  
  
  // On execution started
  IF ( _execute_R.Q )
  THEN
    OnExecStart(AxesGroup := AxesGroup);
  END_IF
  
  
  // On execution cancel  
  IF ( Busy ) AND ( _execute_F.Q ) 
  THEN
    // set cancel flag
   _cancel := TRUE;
  END_IF
  
  IF ( _cancel )
  THEN
    // call Cancel
   _retVal := OnExecCancel(AxesGroup := AxesGroup);
    
    // done or error ?
    IF ( _retVal <> RobotLibraryConstants.RUNNING )
    THEN
      // reset cancel flag
     _cancel := FALSE;
  	END_IF
  END_IF
  
  
  // On execution error clear
  IF ( Error ) AND ( _execute_F.Q )
  THEN
    // set ClearError flag
   _clearError := TRUE;
  END_IF
  
  IF ( _clearError )
  THEN
   _retVal := OnExecErrorClear(AxesGroup := AxesGroup); 
  
    // done or error ?
    IF ( _retVal <> RobotLibraryConstants.RUNNING )
    THEN
      // reset ClearError flag
     _clearError := FALSE;
  	END_IF
  END_IF

END_METHOD

METHOD PROTECTED OnExecCancel : DINT
VAR_IN_OUT
  /// Robot assignment of function
  AxesGroup : AxesGroup; 
END_VAR
VAR
  /// internal return value 
 _retVal    : DINT;
END_VAR

  // Create log entry
  CreateLogMessagePara1 ( Timestamp   := AxesGroup.State.SystemTime,
                          MessageType := MessageType.CMD,
                          Severity    := Severity.DEBUG,
                          MessageCode := 0,
                          MessageText := 'Execution of {1} cancled ',
                          Para1       := MyType);                 
  
  // try to remove cmd
  _retVal := AxesGroup.Acyclic.ActiveCommandRegister.RemoveCmd(_uniqueID);
  
  
  IF (_retVal = RobotLibraryConstants.OK)
  THEN
    // Create log entry
    CreateLogMessagePara1 ( Timestamp   := AxesGroup.State.SystemTime,
                            MessageType := MessageType.CMD,
                            Severity    := Severity.DEBUG,
                            MessageCode := 0,
                            MessageText := '{1} successfully removed from ACR',
                            Para1       := MyType);                 
  ELSE
    // Create log entry
    CreateLogMessagePara1 ( Timestamp   := AxesGroup.State.SystemTime,
                            MessageType := MessageType.CMD,
                            Severity    := Severity.DEBUG,
                            MessageCode := 0,
                            MessageText := '{1} was not removed from ACR because execution was already in progress',
                            Para1       := MyType);                 
  END_IF
  
  
  OnExecCancel := Reset();

END_METHOD

METHOD PROTECTED OnExecErrorClear : DINT
VAR_IN_OUT
  /// Robot assignment of function
  AxesGroup : AxesGroup; 
END_VAR

  OnExecErrorClear := Reset();

END_METHOD

METHOD PROTECTED OnExecRun : DINT
VAR_IN_OUT
  /// Robot assignment of function
  AxesGroup : AxesGroup; 
END_VAR

  // ST-FIX F189: execution context of a running command with ProcessingMode (spec 5.5.12, tables 7-1, 7-4, 7-5):
  // a change of ProcessingMode / SequenceFlag is not applied to a running command; DEACTIVATE ends it (F104)
  IF ( _ctxUsed ) AND ( _uniqueID <> 0 ) AND ( NOT Error )
  THEN
    IF ( NOT _ctxStored )
    THEN
      // execution context of the started command
      _ctxProcessingMode := _ctxActualProcessingMode;
      _ctxSequenceFlag   := _ctxActualSequenceFlag;
      _ctxStored         := TRUE;
      _ctxParChanged     := FALSE;
      _ctxInfoShown      := FALSE;
    ELSE
      _ctxChanged    := ( _ctxActualProcessingMode <> ProcessingModeEnum.DEACTIVATE ) AND
                        (( _ctxActualProcessingMode <> _ctxProcessingMode ) OR
                         ( _ctxActualSequenceFlag   <> _ctxSequenceFlag   ));
      _ctxContinuous := ( _ctxProcessingMode = ProcessingModeEnum.CONTINUOUS         ) OR
                        ( _ctxProcessingMode = ProcessingModeEnum.TRIGGER_CONTINUOUS );
      _ctxTrigger    := ( _ctxProcessingMode >= ProcessingModeEnum.TRIGGER_BUFFERED );
      // a parameter of ParCmd was changed since the start or the last rising edge of Execute
      IF ( _parameterChanged )
      THEN
        _ctxParChanged := TRUE;
      END_IF
  
      IF ( _ctxContinuous ) OR ( _ctxTrigger )
      THEN
        // new rising edge of Execute while the command is bound to its instance on the RC
        IF ( _executeRestart_R.Q ) AND ( _ctxActualProcessingMode <> ProcessingModeEnum.DEACTIVATE )
        THEN
          IF ( _ctxChanged )
          THEN
            // execution relevant parameter changed: ProcessingMode DEACTIVATE first (table 7-4)
            SetWarning( WarningID := RobotLibraryWarningIdEnum.WARN_PARAM_CHANGE_NOT_POSSIBLE_DEACTIVATE_FIRST_CTX, Overwrite := TRUE );
          ELSIF ( _ctxParChanged ) AND ( _ctxTrigger )
          THEN
            // parameter of a trigger related command changed: ProcessingMode DEACTIVATE first (table 7-4)
            SetWarning( WarningID := RobotLibraryWarningIdEnum.WARN_PARAM_CHANGE_NOT_POSSIBLE_DEACTIVATE_FIRST, Overwrite := TRUE );
          ELSIF ( _ctxProcessingMode = ProcessingModeEnum.CONTINUOUS )
          THEN
            // executed again without a parameter change (table 7-5)
            SetInfo( InfoID := RobotLibraryInfoIdEnum.INFO_CMD_BOUND_TO_INSTANCE_CONTINUOUS_MODE, Overwrite := TRUE );
          ELSE
            SetInfo( InfoID := RobotLibraryInfoIdEnum.INFO_CMD_BOUND_TO_INSTANCE_TRIGGER_MODE, Overwrite := TRUE );
          END_IF
          _ctxParChanged := FALSE;
        ELSIF ( _ctxChanged ) AND ( _ctxContinuous ) AND ( NOT _ctxInfoShown )
        THEN
          // execution relevant parameter changed: not applied continuously (table 7-5)
          SetInfo( InfoID := RobotLibraryInfoIdEnum.INFO_CONTINUOUS_UPDATE_NOT_POSSIBLE, Overwrite := TRUE );
          _ctxInfoShown := TRUE;
        END_IF
      ELSIF ( _ctxChanged )
      THEN
        // single execution: ProcessingMode / SequenceFlag changed while the command runs (table 7-1)
        AxesGroup.Acyclic.ActiveCommandRegister.RemoveCmd( UniqueID := _uniqueID );
        SetError( ErrorID := RobotLibraryErrorIdEnum.ERR_PROCSEQFLAG_CHANGED, Overwrite := TRUE );
        // Create log entry (the command keeps running on the RC)
        CreateLogMessagePara1 ( Timestamp   := AxesGroup.State.SystemTime,
                                MessageType := MessageType.CMD,
                                Severity    := Severity.ERROR,
                                MessageCode := ErrorID,
                                MessageText := 'ProcessingMode or SequenceFlag of {1} changed while the command was running',
                                Para1       := MyType);
        OnUpdateStateFlags( State := CmdMessageState.ERROR );
      END_IF
    END_IF
  ELSIF ( _uniqueID = 0 )
  THEN
    _ctxStored := FALSE;
  END_IF

END_METHOD

METHOD PROTECTED OnExecStart : DINT
VAR_IN_OUT
  /// Robot assignment of function
  AxesGroup : AxesGroup; 
END_VAR

  // ST-FIX F71: Priority (1 = very high ... 4 = low, table 7-1)
  IF ( Priority < PriorityLevel.VERY_HIGH )
  THEN
    SetError( ErrorID := RobotLibraryErrorIdEnum.ERR_PRIORITY_TOO_HIGH, Overwrite := TRUE );
    // Create log entry
    CreateLogMessage ( Timestamp   := AxesGroup.State.SystemTime,
                       MessageType := MessageType.CMD,
                       Severity    := Severity.ERROR,
                       MessageCode := ErrorID,
                       MessageText := 'Invalid input Priority: higher than VERY_HIGH');
    Error := TRUE;
  ELSIF ( Priority > PriorityLevel.LOW )
  THEN
    SetError( ErrorID := RobotLibraryErrorIdEnum.ERR_PRIORITY_TOO_LOW, Overwrite := TRUE );
    // Create log entry
    CreateLogMessage ( Timestamp   := AxesGroup.State.SystemTime,
                       MessageType := MessageType.CMD,
                       Severity    := Severity.ERROR,
                       MessageCode := ErrorID,
                       MessageText := 'Invalid input Priority: lower than LOW');
    Error := TRUE;
  END_IF

END_METHOD

METHOD PROTECTED OnUpdateStateFlags
VAR_INPUT
  /// Command message state
  State : CmdMessageState;
END_VAR

  // Reset State flags
  Done := FALSE;
  
  CASE State OF
  
    // No operation or process is active
    CmdMessageState.EMPTY               :;
    // Created but not yet started
    CmdMessageState.CREATED             :;
    // Buffered and awaiting execution
    CmdMessageState.BUFFERED            :;
    // Buffered in planner for future execution
    CmdMessageState.BUFFERED_IN_PLANNER :;
    // Currently active and in progress
    CmdMessageState.ACTIVE              :;
    // Interrupted and awaiting continuation
    CmdMessageState.INTERRUPTED         :;
    // Requested for abort
    CmdMessageState.ABORT_REQUEST       :;
    // Successfully completed
    CmdMessageState.DONE                : Done := TRUE;
                                          Busy := FALSE;
    // Aborted before completion
    CmdMessageState.ABORTED             : Busy := FALSE;
    // Encountered an error during execution
    CmdMessageState.ERROR               : Error := TRUE;
                                          Busy  := FALSE;
  END_CASE

END_METHOD

METHOD PROTECTED Reset : DINT
VAR_INPUT
END_VAR

  Reset := SUPER^.Reset();
  
  Done := FALSE;
  Busy := FALSE;

END_METHOD

