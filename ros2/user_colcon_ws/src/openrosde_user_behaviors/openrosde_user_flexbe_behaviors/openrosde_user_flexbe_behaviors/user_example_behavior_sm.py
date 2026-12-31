#!/usr/bin/env python3
# -*- coding: utf-8 -*-

###########################################################
#               WARNING: Generated code!                  #
#              **************************                 #
# Manual changes may get lost if file is generated again. #
# Only code inside the [MANUAL] tags will be kept.        #
###########################################################

"""
Define User Example Behavior.

Minimal user-overlay behavior, which logs a message and waits, to show that the user workspace builds and that FlexBE loads it.

Created on Wed Dec 30 2026
@author: OpenRoSDE User
"""


from flexbe_core import Autonomy
from flexbe_core import Behavior
from flexbe_core import ConcurrencyContainer
from flexbe_core import Logger
from flexbe_core import OperatableStateMachine
from flexbe_core import PriorityContainer
from flexbe_core import initialize_flexbe_core
from flexbe_states.log_state import LogState
from flexbe_states.wait_state import WaitState

# Additional imports can be added inside the following tags
# [MANUAL_IMPORT]

# [/MANUAL_IMPORT]


class UserExampleBehaviorSM(Behavior):
    """
    Define User Example Behavior.

    Minimal user-overlay behavior, which logs a message and waits, to show that the user workspace builds and that FlexBE loads it.
    """

    def __init__(self, node):
        super().__init__()
        self.name = 'User Example Behavior'

        # parameters of this behavior
        self.add_parameter('wait_time', 1.0)

        # references to used behaviors
        initialize_flexbe_core(node)

        # Additional initialization code can be added inside the following tags
        # [MANUAL_INIT]

        # [/MANUAL_INIT]

        # Behavior comments:

    def create(self):
        # x:633 y:190, x:83 y:190
        _state_machine = OperatableStateMachine(outcomes=['finished', 'failed'])

        # Additional creation code can be added inside the following tags
        # [MANUAL_CREATE]

        # [/MANUAL_CREATE]
        with _state_machine:
            # x:225 y:74
            OperatableStateMachine.add('LogMessage',
                                       LogState(text='Hello from the OpenRoSDE user overlay!', severity=Logger.REPORT_HINT),
                                       transitions={'done': 'WaitAfterMessage'},
                                       autonomy={'done': Autonomy.Off})

            # x:553 y:74
            OperatableStateMachine.add('WaitAfterMessage',
                                       WaitState(wait_time=self.wait_time),
                                       transitions={'done': 'finished'},
                                       autonomy={'done': Autonomy.Off})

        return _state_machine

    # Private functions can be added inside the following tags
    # [MANUAL_FUNC]

    # [/MANUAL_FUNC]
